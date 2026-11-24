package gn.sigtb.terrain.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import gn.sigtb.terrain.PhotoPrete
import gn.sigtb.terrain.coeur.Assistance
import gn.sigtb.terrain.coeur.Consignes
import gn.sigtb.terrain.coeur.EtatLecture
import gn.sigtb.terrain.coeur.Mission
import gn.sigtb.terrain.coeur.MotifAssistance
import gn.sigtb.terrain.coeur.VoyageSuivant

// Espace chauffeur (D-215) : voyages suivants, consignes du bureau, demande d'aide.
// Gros boutons, peu de texte ; tout part par la file hors ligne.

/** Voyages suivants du camion pour le poste (liste courte, lue avec l'objet service). */
@Composable
fun VoyagesSuivants(voyages: List<VoyageSuivant>) {
    if (voyages.isEmpty()) return
    Text("Ensuite (${voyages.size})", fontSize = 19.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.semantics { heading() })
    voyages.forEach { v -> Text(Mission.resumeSuivant(v), fontSize = 17.sp) }
}

/**
 * Consignes du dispatch : les non lues d'abord, un bouton « J'ai lu » par consigne. L'accuse part
 * dans la file ; tant que le serveur ne l'a pas, la consigne est « lue : accuse en attente ».
 */
@Composable
fun CarteConsignes(vm: TerrainViewModel) {
    val etat by vm.etat.collectAsStateWithLifecycle()
    val locaux by vm.accusesLocaux.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    val nonLues = Consignes.nonLues(etat.consignes, locaux)
    Card(
        Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = if (nonLues > 0) Color(0xFFFFF4E5) else Color(0xFFF1F3F4)),
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                if (nonLues > 0) "Consignes du bureau : $nonLues a lire" else "Consignes du bureau",
                fontSize = 21.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() },
            )
            if (etat.consignes.isEmpty()) {
                Text("Aucune consigne en cours.", fontSize = 18.sp, color = GRIS)
            }
            Consignes.ordonner(etat.consignes, locaux).forEach { c ->
                val e = Consignes.etat(c, locaux)
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        Consignes.libelleCategorie(c.categorie) + (c.tripReference?.let { " - voyage $it" } ?: ""),
                        fontSize = 16.sp, color = GRIS, fontWeight = FontWeight.Medium,
                    )
                    Text(c.texte, fontSize = 20.sp, fontWeight = if (e == EtatLecture.NON_LUE) FontWeight.Bold else FontWeight.Normal)
                    Text("Envoyee ${heure(c.emiseLeMs)}", fontSize = 15.sp, color = GRIS)
                    if (e == EtatLecture.NON_LUE) {
                        GrosBouton("J'ai lu", actif = !occupe, couleur = VERT) { vm.accuserLecture(c.id) }
                    } else {
                        Text(
                            e.libelle + (c.luLeMs?.let { " (${heure(it)})" } ?: ""),
                            fontSize = 16.sp, color = if (e == EtatLecture.LUE) VERT else ORANGE,
                        )
                    }
                }
            }
            Text("Liste lue ${age(etat.serviceRecuMs, System.currentTimeMillis())}", fontSize = 15.sp, color = GRIS)
        }
    }
}

/**
 * Demande d'aide : un motif en gros bouton, une precision facultative (obligatoire pour « Autre »),
 * jusqu'a 3 photos. Le bureau la recoit comme un evenement a traiter ; rien d'autre n'est cree.
 */
@Composable
fun EcranAssistance(vm: TerrainViewModel, actions: ActionsSysteme, retour: () -> Unit) {
    val etat by vm.etat.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    var motifCode by rememberSaveable { mutableStateOf<String?>(null) }
    var description by rememberSaveable { mutableStateOf("") }
    val photos = remember { mutableStateListOf<PhotoPrete>() }
    val motif = MotifAssistance.depuisCode(motifCode)

    Text("Demander de l'aide", fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
    if (!etat.serviceOuvert) {
        Bandeau("Aucun service ouvert : la demande partira sans nom de chauffeur.", ORANGE)
    }
    if (motif == null) {
        Text("Quelle difficulte ?", fontSize = 20.sp)
        MotifAssistance.entries.chunked(2).forEach { paire ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                paire.forEach { m ->
                    Button(
                        onClick = { motifCode = m.code },
                        modifier = Modifier.weight(1f).height(88.dp),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = if (m == MotifAssistance.ACCIDENT || m == MotifAssistance.SANTE) ROUGE
                            else MaterialTheme.colorScheme.primary,
                        ),
                    ) { Text(m.libelle, fontSize = 20.sp, fontWeight = FontWeight.SemiBold) }
                }
                if (paire.size == 1) Spacer(Modifier.weight(1f))
            }
        }
        BoutonSecondaire("Retour", retour)
        return
    }
    Text(motif.libelle, fontSize = 22.sp, fontWeight = FontWeight.SemiBold)
    OutlinedTextField(
        value = description, onValueChange = { description = it.take(2000) },
        label = { Text(if (motif == MotifAssistance.AUTRE) "Preciser la difficulte" else "Precision (facultatif)") },
        modifier = Modifier.fillMaxWidth().height(140.dp),
    )
    ZonePhotos(photos, actions)
    val erreur = Assistance.valider(motif, description)
    erreur?.let { Text(it, fontSize = 17.sp, color = ROUGE) }
    GrosBouton("Envoyer la demande d'aide", actif = erreur == null && !occupe, couleur = ROUGE) {
        vm.demanderAssistance(motif, description, photos.toList()) { ok ->
            if (ok) { photos.clear(); motifCode = null; description = ""; retour() }
        }
    }
    BoutonSecondaire("Annuler") {
        photos.forEach { it.fichier.delete() }
        photos.clear(); motifCode = null; description = ""
    }
}
