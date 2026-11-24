package gn.sigtb.terrain.ui

import gn.sigtb.terrain.coeur.Arrets
import gn.sigtb.terrain.coeur.MessagesCourts
import gn.sigtb.terrain.coeur.MotifsServeur
import gn.sigtb.terrain.coeur.PhaseArret
import gn.sigtb.terrain.coeur.PneusPosition
import gn.sigtb.terrain.coeur.Releve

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
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import gn.sigtb.terrain.BuildConfig
import gn.sigtb.terrain.PhotoPrete
import gn.sigtb.terrain.coeur.Champs
import gn.sigtb.terrain.coeur.Choix
import gn.sigtb.terrain.coeur.Corrections
import gn.sigtb.terrain.coeur.Assistance
import gn.sigtb.terrain.coeur.Consignes
import gn.sigtb.terrain.coeur.ControleDepart
import gn.sigtb.terrain.coeur.EtapesVoyage
import gn.sigtb.terrain.coeur.ListesTerrain
import gn.sigtb.terrain.coeur.MiseAJour
import gn.sigtb.terrain.coeur.Profil
import gn.sigtb.terrain.coeur.SaisiesTerrain
import gn.sigtb.terrain.coeur.StatutDeclaration
import gn.sigtb.terrain.coeur.TypeDeclaration
import gn.sigtb.terrain.coeur.TypeSaisie
import gn.sigtb.terrain.donnees.DeclarationLocale

// ---------------------------------------------------------------------------- profil

/** Premier choix sur une tablette : qui l'utilise (presentation de l'accueil seulement). */
@Composable
fun ChoixProfil(choisir: (Profil) -> Unit) {
    Text("Qui utilise cette tablette ?", fontSize = 22.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
    Text("Le choix range les boutons de l'accueil. Il se change a tout moment.", fontSize = 17.sp, color = GRIS)
    Profil.entries.forEach { p ->
        Button(onClick = { choisir(p) }, modifier = Modifier.fillMaxWidth().heightIn(min = 88.dp)) {
            Column(Modifier.fillMaxWidth().padding(vertical = 6.dp)) {
                Text(p.libelle, fontSize = 23.sp, fontWeight = FontWeight.Bold)
                Text(p.description, fontSize = 16.sp)
            }
        }
    }
}

// ---------------------------------------------------------------------------- composants communs

/** Grille de gros boutons de choix (deux par ligne) ; la valeur choisie est marquee et annoncee. */
@Composable
fun ChoixBoutons(options: List<Choix>, valeur: String?, choisir: (String) -> Unit) {
    options.chunked(2).forEach { paire ->
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            paire.forEach { o ->
                val choisi = o.code == valeur
                Button(
                    onClick = { choisir(o.code) },
                    modifier = Modifier.weight(1f).heightIn(min = 64.dp).semantics { selected = choisi },
                    colors = if (choisi) ButtonDefaults.buttonColors(containerColor = VERT)
                    else ButtonDefaults.buttonColors(containerColor = Color(0xFFE3E8EF), contentColor = Color(0xFF1B1B1F)),
                ) { Text((if (choisi) "[x] " else "") + o.libelle, fontSize = 19.sp, fontWeight = FontWeight.SemiBold) }
            }
            if (paire.size == 1) Spacer(Modifier.weight(1f))
        }
    }
}

@Composable
fun ZonePhotos(photos: MutableList<PhotoPrete>, actions: ActionsSysteme, conseil: String? = null) {
    Text("Photos : ${photos.size} / 3" + (conseil?.let { " ($it)" } ?: ""), fontSize = 17.sp)
    if (photos.size < 3) {
        BoutonSecondaire("Prendre une photo") { actions.prendrePhoto { p -> if (p != null) photos.add(p) } }
    }
}

// Un controle avant depart refuse se refait depuis l'accueil (nouveau controle complet, D-217).
// Arret, releve et message refuses se refont depuis l'accueil (0.6.0).
private val NON_CORRIGEABLES = setOf(EtapesVoyage.TYPE, Consignes.TYPE_LECTURE, Assistance.TYPE, ControleDepart.TYPE,
    PhaseArret.DEBUT.type, PhaseArret.FIN.type, Releve.TYPE, MessagesCourts.TYPE)

fun libelleType(code: String): String = TypeSaisie.depuisCode(code)?.libelle ?: TypeDeclaration.depuisCode(code)?.libelle
    ?: when (code) {
        EtapesVoyage.TYPE -> EtapesVoyage.LIBELLE
        Consignes.TYPE_LECTURE -> Consignes.LIBELLE_LECTURE
        Assistance.TYPE -> Assistance.LIBELLE
        ControleDepart.TYPE -> ControleDepart.LIBELLE
        PhaseArret.DEBUT.type -> "Debut d'arret"
        PhaseArret.FIN.type -> "Fin d'arret"
        Releve.TYPE -> Releve.LIBELLE
        MessagesCourts.TYPE -> MessagesCourts.LIBELLE
        else -> code
    }

private fun couleurStatut(statut: String): Color = when (statut) {
    StatutDeclaration.SYNCHRONISEE -> VERT
    StatutDeclaration.A_ARBITRER, StatutDeclaration.ERREUR_DEFINITIVE -> ROUGE
    StatutDeclaration.REMPLACEE -> GRIS
    else -> ORANGE
}

/** Rappel de la saisie refusee en tete du formulaire de correction : valeurs et motif du serveur. */
@Composable
fun CarteOrigine(o: DeclarationLocale) {
    Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color(0xFFFDECEA))) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Saisie refusee du ${heure(o.captureLe)}", fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
            TypeSaisie.depuisCode(o.type)?.let { t -> Text(SaisiesTerrain.resume(t, SaisiesTerrain.decoderChamps(o.valeurs)), fontSize = 17.sp) }
            o.observation?.let { Text("Observation : $it", fontSize = 16.sp) }
            Text("Motif du serveur : ${MotifsServeur.lisible(o.motif) ?: "non transmis"}", fontSize = 17.sp, color = ROUGE)
            Text("La correction part comme une nouvelle saisie liee a celle-ci ; la saisie refusee reste conservee.", fontSize = 15.sp, color = GRIS)
        }
    }
}

/** Ligne de la file locale : type, heure, valeurs, etat lisible, motif, lien de correction. */
@Composable
fun CarteLigne(d: DeclarationLocale, corriger: (() -> Unit)?) {
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("${libelleType(d.type)} - ${heure(d.captureLe)}", fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
            TypeSaisie.depuisCode(d.type)?.let { t -> Text(SaisiesTerrain.resume(t, SaisiesTerrain.decoderChamps(d.valeurs)), fontSize = 17.sp) }
            if (d.type == EtapesVoyage.TYPE) Text(EtapesVoyage.resume(d.valeurs), fontSize = 17.sp)
            if (d.type == Assistance.TYPE) Text(Assistance.resume(d.valeurs), fontSize = 17.sp)
            if (d.type == ControleDepart.TYPE) Text(ControleDepart.resume(d.valeurs), fontSize = 17.sp)
            if (PhaseArret.depuisType(d.type) != null) Text(Arrets.resume(d.type, d.valeurs), fontSize = 17.sp)
            if (d.type == Releve.TYPE) Text(Releve.resume(d.valeurs), fontSize = 17.sp)
            if (d.type == MessagesCourts.TYPE) Text(MessagesCourts.resume(d.valeurs), fontSize = 17.sp)
            PneusPosition.positionDe(d.valeurs)?.let { if (d.type == TypeDeclaration.PROBLEME_PNEUMATIQUE.code) Text("Position du pneu : $it", fontSize = 17.sp) }
            Text(StatutDeclaration.libelle(d.statut), color = couleurStatut(d.statut), fontSize = 17.sp, fontWeight = FontWeight.Medium)
            d.motif?.let { Text("Motif : ${MotifsServeur.lisible(it)}", fontSize = 16.sp, color = GRIS) }
            d.corrigeClientId?.let { Text("Corrige une saisie refusee", fontSize = 15.sp, color = GRIS) }
            if (d.statut == StatutDeclaration.REMPLACEE) Text("Conservee pour la tracabilite ; elle n'est plus envoyee.", fontSize = 15.sp, color = GRIS)
            if (corriger != null) {
                Button(onClick = corriger, modifier = Modifier.fillMaxWidth().height(60.dp)) { Text("Corriger", fontSize = 19.sp) }
            }
        }
    }
}

// ---------------------------------------------------------------------------- saisies structurees (D-221)

/**
 * Formulaire d'une saisie structuree : gros boutons pour les listes (copiees du serveur, avec leur
 * heure), clavier numerique pour les nombres, photo du justificatif. La saisie part dans la file
 * locale (hors ligne possible) ; en correction, elle est liee a la saisie refusee (D-210).
 */
@Composable
fun EcranSaisie(vm: TerrainViewModel, actions: ActionsSysteme, type: TypeSaisie, origineId: String?, retour: () -> Unit) {
    val etat by vm.etat.collectAsStateWithLifecycle()
    val recentes by vm.declarationsRecentes.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    val origine = origineId?.let { id -> recentes.firstOrNull { it.clientId == id } }
    val initiales = remember(origineId, origine?.clientId) { SaisiesTerrain.decoderChamps(origine?.valeurs) }
    val champs = remember(origineId, origine?.clientId) { mutableStateMapOf<String, String>().apply { putAll(initiales) } }
    var observation by rememberSaveable(origineId, origine?.clientId) { mutableStateOf(origine?.observation.orEmpty()) }
    var tente by remember { mutableStateOf(false) }
    val photos = remember { mutableStateListOf<PhotoPrete>() }
    val listes = etat.listes

    Text(if (origineId != null) "Corriger : ${type.libelle}" else type.libelle, fontSize = 24.sp, fontWeight = FontWeight.Bold,
        modifier = Modifier.semantics { heading() })
    if (origineId != null) {
        if (origine == null) {
            Text(if (recentes.isEmpty()) "Lecture de la saisie d'origine..." else "Saisie d'origine introuvable sur la tablette.", fontSize = 18.sp, color = ROUGE)
            BoutonSecondaire("Retour", retour)
            return
        }
        CarteOrigine(origine)
    }
    Text("Camion : ${etat.immatriculation ?: listes?.immatriculation ?: "non associe"}", fontSize = 18.sp)
    if (!etat.serviceOuvert && type != TypeSaisie.IMMOBILISATION_FIN) {
        Text("Aucun service chauffeur ouvert : la saisie part sans chauffeur.", fontSize = 16.sp, color = ORANGE)
    }

    // Listes de choix : copie datee ; sans copie, le formulaire qui en depend attend une connexion.
    val manquantes = ListesTerrain.manquantes(listes, type)
    if (type.champs.any { it in ListesTerrain.CHAMPS_LISTE }) {
        Text(
            listes?.let { "Listes du serveur du ${heure(it.serveurLeMs ?: it.recueLeMs)} (copie sur la tablette, pas un affichage en direct)" }
                ?: "Listes de choix jamais recues sur cette tablette.",
            fontSize = 15.sp, color = if (listes == null) ORANGE else GRIS,
        )
    }
    if (manquantes.isNotEmpty()) {
        Bandeau("Listes non recues (${manquantes.joinToString { Champs.libelle(it) }}) : connecter la tablette puis actualiser.", ORANGE)
        BoutonSecondaire(if (occupe) "Lecture..." else "Actualiser les listes") { vm.actualiserListes() }
    }

    val erreurs = if (tente) SaisiesTerrain.valider(type, champs) else emptyMap()
    erreurs[""]?.let { Text(it, fontSize = 17.sp, color = ROUGE, fontWeight = FontWeight.SemiBold) }

    type.champs.forEach { cle ->
        // Unite du compteur au plein : seulement si un compteur est saisi.
        if (cle == Champs.UNITE_COMPTEUR && champs[Champs.COMPTEUR].isNullOrBlank()) return@forEach
        if (cle in ListesTerrain.CHAMPS_LISTE) {
            val options = listes?.pour(cle) ?: return@forEach
            if (cle == Champs.VOYAGE && listes?.voyages.isNullOrEmpty() && etat.tripIdEnCours == null) return@forEach
            Text(Champs.libelle(cle), fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
            if (cle == Champs.VOYAGE && champs[cle] == null) {
                Text(if (etat.tripIdEnCours != null) "Par defaut : voyage en cours du service" else "Par defaut : sans voyage", fontSize = 15.sp, color = GRIS)
            }
            ChoixBoutons(options, champs[cle]) { champs[cle] = it }
            erreurs[cle]?.let { Text(it, fontSize = 16.sp, color = ROUGE) }
        } else {
            val numerique = cle in Champs.NUMERIQUES
            OutlinedTextField(
                value = champs[cle].orEmpty(),
                onValueChange = { v -> champs[cle] = if (numerique) v.filter { it.isDigit() || it == ',' || it == '.' }.take(12) else v.take(50) },
                label = { Text(Champs.libelle(cle) + if (cle in setOf(Champs.POIDS_NET, Champs.POIDS_BRUT, Champs.TARE)) " (${champs[Champs.UNITE_POIDS] ?: "unite ?"})" else "") },
                singleLine = true, modifier = Modifier.fillMaxWidth(),
                textStyle = MaterialTheme.typography.headlineSmall,
                isError = erreurs[cle] != null,
                supportingText = erreurs[cle]?.let { m -> { Text(m, fontSize = 16.sp) } },
                keyboardOptions = if (numerique) KeyboardOptions(keyboardType = KeyboardType.Decimal)
                else KeyboardOptions(capitalization = KeyboardCapitalization.Characters),
            )
        }
    }
    if (type == TypeSaisie.TICKET_PESEE) {
        Text("Saisir le poids net, ou le brut et la tare, tels qu'ecrits sur le ticket. Rien n'est calcule par la tablette.", fontSize = 15.sp, color = GRIS)
    }
    OutlinedTextField(
        value = observation, onValueChange = { observation = it.take(1000) },
        label = { Text("Observation (facultatif)") },
        modifier = Modifier.fillMaxWidth().height(120.dp),
        textStyle = MaterialTheme.typography.bodyLarge,
    )
    ZonePhotos(photos, actions, conseil = when (type) {
        TypeSaisie.TICKET_PESEE -> "photo du ticket conseillee"
        TypeSaisie.CARBURANT -> "photo du bon conseillee"
        TypeSaisie.RELEVE_COMPTEUR -> "photo du compteur conseillee"
        else -> null
    })
    GrosBouton(
        if (occupe) "Enregistrement..." else if (origineId != null) "Enregistrer la correction" else "Enregistrer",
        actif = !occupe && manquantes.isEmpty(), couleur = VERT,
    ) {
        tente = true
        if (SaisiesTerrain.valider(type, champs).isEmpty()) {
            vm.saisir(type, champs.toMap(), observation, photos.toList(), origineId) { ok ->
                if (ok) { photos.clear(); champs.clear(); observation = ""; tente = false; retour() }
            }
        }
    }
    BoutonSecondaire("Annuler") { photos.forEach { it.fichier.delete() }; photos.clear(); retour() }
}

/** Immobilisation : debut (avec cause) ou fin ; l'evenement est rattache au bureau a l'immobilisation. */
@Composable
fun EcranImmobilisation(ouvrir: (TypeSaisie, String?) -> Unit, retour: () -> Unit) {
    Text("Immobilisation de l'engin", fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
    Text("Declarer l'arret de l'engin et sa remise en service. Le bureau rattache la declaration a l'immobilisation.", fontSize = 17.sp)
    GrosBouton("Debut : l'engin est arrete", couleur = ROUGE) { ouvrir(TypeSaisie.IMMOBILISATION_DEBUT, null) }
    GrosBouton("Fin : l'engin repart", couleur = VERT) { ouvrir(TypeSaisie.IMMOBILISATION_FIN, null) }
    BoutonSecondaire("Retour", retour)
}

/**
 * Mes saisies : toute la file locale avec son etat (sur la tablette, envoyee, confirmee, refusee,
 * corrigee). Les refusees viennent en premier, avec le bouton « Corriger » quand le serveur
 * accepterait le lien (D-210). Rien n'est supprime.
 */
@Composable
fun EcranMesSaisies(
    vm: TerrainViewModel, ouvrirSaisie: (TypeSaisie, String?) -> Unit, corrigerDeclaration: (String) -> Unit, retour: () -> Unit,
) {
    val recentes by vm.declarationsRecentes.collectAsStateWithLifecycle()
    Text("Mes saisies", fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
    if (recentes.isEmpty()) {
        Text("Aucune saisie sur cette tablette.", fontSize = 18.sp, color = GRIS)
        BoutonSecondaire("Retour", retour)
        return
    }
    // Une etape, un accuse de lecture ou une demande d'aide refuses ne se corrigent pas : le chauffeur
    // recommence depuis l'accueil (D-213, D-215).
    val (aCorriger, autres) = recentes.partition {
        it.type !in NON_CORRIGEABLES && Corrections.peutCorriger(it.statut, it.objetServeurId, it.remplaceePar, it.codeRefus)
    }
    if (aCorriger.isNotEmpty()) {
        Text("A corriger (${aCorriger.size})", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = ROUGE,
            modifier = Modifier.semantics { heading() })
        aCorriger.forEach { d ->
            CarteLigne(d) {
                val t = TypeSaisie.depuisCode(d.type)
                if (t != null) ouvrirSaisie(t, d.clientId) else corrigerDeclaration(d.clientId)
            }
        }
    }
    Text("Toutes les saisies recentes", fontSize = 20.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
    autres.forEach { d -> CarteLigne(d, corriger = null) }
    BoutonSecondaire("Envoyer maintenant") { vm.envoyerMaintenant() }
    BoutonSecondaire("Retour", retour)
}

// ---------------------------------------------------------------------------- mise a jour integree (D-221)

/**
 * Mise a jour sans desinstaller : version installee et publiee, autorisation « sources
 * inconnues » guidee, telechargement avec progression, verification SHA-256, installation
 * par-dessus. Les saisies en attente et l'enregistrement de la tablette sont conserves.
 */
@Composable
fun EcranMiseAJour(vm: TerrainViewModel, actions: ActionsSysteme, retour: () -> Unit) {
    val e by vm.etat.collectAsStateWithLifecycle()
    val inst by vm.instantane.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    val progression by vm.progression.collectAsStateWithLifecycle()
    val enAttente by vm.declarationsEnAttente.collectAsStateWithLifecycle()
    val positions by vm.positionsEnAttente.collectAsStateWithLifecycle()
    // Relue a chaque rafraichissement de l'instantane (retour de la page de reglages Android).
    val autorisee = remember(inst.maintenantMs) { vm.installationAutorisee() }
    val fiche = e.majFiche

    Text("Mise a jour de l'application", fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp)) {
            Ligne("Version installee", "${BuildConfig.VERSION_NAME} (code ${BuildConfig.VERSION_CODE})")
            Ligne("Version publiee", fiche?.let { "${it.version}${it.versionCode?.let { c -> " (code $c)" } ?: ""}" } ?: "aucune plus recente connue")
            fiche?.let {
                Ligne("Taille", "%.1f Mo".format(it.tailleOctets / 1_048_576.0))
                Ligne("Publiee le", it.publieLe)
                Ligne("Empreinte SHA-256", it.sha256.take(16) + "...")
            }
            Ligne("Derniere verification", heure(e.majVerifieeMs))
            e.majMessage?.let { Ligne("Etat", it) }
        }
    }
    Text(
        "La mise a jour s'installe par-dessus l'application : les $enAttente saisie(s) et $positions position(s) en attente, " +
            "l'enregistrement de la tablette et le service restent en place. Ne jamais desinstaller l'application.",
        fontSize = 17.sp,
    )
    BoutonSecondaire(if (occupe && progression == null) "Verification..." else "Verifier maintenant") { vm.verifierMiseAJour() }
    if (fiche != null) {
        if (!autorisee) {
            Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color(0xFFFFF4E5))) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Autorisation necessaire (une seule fois)", fontSize = 20.sp, fontWeight = FontWeight.Bold)
                    Text("1. Toucher « Autoriser l'installation ».", fontSize = 17.sp)
                    Text("2. Sur la page d'Android, activer « Autoriser depuis cette source » pour SIGTB Terrain.", fontSize = 17.sp)
                    Text("3. Revenir avec la touche Retour : le bouton d'installation s'active.", fontSize = 17.sp)
                    BoutonSecondaire("Autoriser l'installation", actions.ouvrirAutorisationInstallation)
                }
            }
        }
        progression?.let { (recu, total) ->
            val f = if (total > 0) (recu.toFloat() / total).coerceIn(0f, 1f) else 0f
            Text("Telechargement : ${(f * 100).toInt()} %", fontSize = 18.sp,
                modifier = Modifier.semantics { contentDescription = "Telechargement a ${(f * 100).toInt()} pour cent" })
            LinearProgressIndicator(progress = { f }, modifier = Modifier.fillMaxWidth().height(10.dp))
        }
        GrosBouton(
            if (occupe && progression != null) "Telechargement..." else "Telecharger et installer ${fiche.version}",
            actif = !occupe && autorisee && inst.reseau != "aucun", couleur = VERT,
        ) { vm.installerMiseAJour() }
        Text("Le fichier est verifie (taille, empreinte SHA-256, application et signature) avant toute installation ; " +
            "un fichier non conforme est efface. Android demande ensuite de confirmer.", fontSize = 15.sp, color = GRIS)
    }
    OutlinedButton(onClick = { actions.ouvrirLien(MiseAJour.adresseApk(BuildConfig.SIGTB_URL)) }, modifier = Modifier.fillMaxWidth()) {
        Text("Secours : ouvrir le lien dans le navigateur", fontSize = 16.sp)
    }
    BoutonSecondaire("Retour", retour)
}
