import 'ai_prompt_texts.dart';

const _next = 'Prochaines étapes – tableau : Tâche | Responsable | Échéance';
const _again = "Points à réécouter – avec l'heure";

/// Report prompts in French (see ai_prompts.dart).
const frPrompts = PromptTexts(
  langLabel: 'Langue du rapport : ',
  pair: '{a}, avec le même texte sous chaque paragraphe en {b}',
  meetingLang: 'la langue principale de la réunion',
  pageA3: 'A3 paysage, 1 page',
  pageA4: 'A4 portrait, 1–2 pages',
  stamp: '- En haut à droite, trois cases de signature vides : Rédigé (作成) | Vérifié (確認) | Approuvé (承認).',
  mark: '- En bas de chaque page, à gauche : "MeetNote · {site}" en gris 9 pt, avec un lien vers {url} ; numéro de page à droite. Filigrane : le mot "MeetNote" en gris très pâle, en diagonale, derrière le contenu.',
  ownRole: 'responsable du compte rendu de la réunion',
  ownDoc: 'un rapport selon mon modèle',
  frame: '''
Tu es {role}. À partir de la transcription de réunion jointe, rédige {doc}. {langLine}

CONTENU (dans cet ordre ; omets les rubriques vides)
{sections}

RÈGLES
- Utilise uniquement ce qui figure dans la transcription ; si une information manque, écris "pas clair". Elle vient d'une reconnaissance vocale et peut contenir des mots erronés : signale les passages douteux par ⚠ et l'heure.
- Distingue ce qui est décidé, ce qui est encore en discussion et ce que tu recommandes.
- Phrases courtes ; chiffres, noms et dates exacts.{rule}

MISE EN FORME (rapport d'entreprise japonais)
- Crée un fichier PDF (Word si c'est impossible) : {page}, marges de 2 cm, avec numéros de page.
- En haut : titre du rapport centré, 16 pt gras ; date à droite ; puis un cadre à deux colonnes (libellé gris | contenu) : réunion, date et heure, participants, durée.{stamp}
- Rubriques numérotées, titres 12 pt gras sur fond gris clair ; texte 10,5 pt ; une seule police.
- Tableaux à bordures fines sur toute la largeur, première ligne grise ; ne coupe aucune ligne entre deux pages.{mark}
- Si tu ne peux pas créer de fichier, réponds dans la discussion avec la même mise en forme.''',
  reports: {
    'exec': PromptText(
      'assistant de direction',
      'un rapport pour la direction',
      [
        'Conclusion principale – 2–3 phrases',
        'Décisions attendues de la direction – tableau : Sujet | Situation | Proposition',
        'Ce qui a été convenu – puces',
        'Risques et traitement – numérotés, le plus important en premier',
        _next,
        _again,
      ],
    ),
    'minutes': PromptText(
      'responsable du compte rendu de la réunion',
      'le compte rendu de la réunion (議事録)',
      [
        'Objectif et résultat – 2–3 phrases',
        'Contenu par sujet – tableau : Sujet | Idées principales (qui) | Résultat',
        'Décisions – tableau : N° | Décision | Décidé par',
        _next,
        'Points en suspens et prochaine réunion – puces',
      ],
    ),
    'tasks': PromptText(
      'responsable de la coordination des tâches',
      "une feuille d'attribution et de suivi des tâches",
      [
        "Vue d'ensemble – nombre de tâches, la plus urgente",
        'Feuille de tâches – tableau : N° | Tâche | Responsable | Échéance | Priorité (haute/moyenne/basse) | État',
        'Tâches sans responsable ou sans échéance – tableau : Tâche | Ce qui manque | Suggestion',
        "Dépendances – ce qui doit être terminé d'abord",
      ],
    ),
    'daily': PromptText(
      "membre d'une équipe qui rend compte à son responsable",
      'un rapport quotidien ou hebdomadaire (日報・週報)',
      [
        'Points marquants – 2–3 phrases',
        'Travail effectué – tableau : Travail | Résultat | Avancement',
        'Problèmes et mesures – tableau : Problème | Cause | Mesure',
        'Plan de la période suivante – tableau : Tâche | Responsable | Échéance',
        'Aide attendue du responsable',
      ],
    ),
    'horenso': PromptText(
      "membre d'une équipe dans une entreprise japonaise",
      'un rapport Ho-Ren-So (報告・連絡・相談)',
      [
        'Conclusion – 1–2 phrases',
        'Rapport (報告) – tableau : Sujet | Situation | Résultat',
        'Information (連絡) – tableau : Information | Qui doit la connaître | Quand',
        "Consultation (相談) – tableau : Question | Options | Avis de l'auteur | Réponse nécessaire avant le",
      ],
    ),
    'ringi': PromptText(
      "la personne qui demande l'approbation",
      "une demande d'approbation (稟議書)",
      [
        'Objet de la demande – tableau : Demande | Montant | Période | Fournisseur',
        'Motif et objectif',
        'Comparaison des options – tableau : Option | Coût | Avantages | Inconvénients',
        'Bénéfice attendu – uniquement des chiffres cités',
        'Risques et prévention – tableau : Risque | Prévention',
        'Ce qui manque avant de pouvoir la soumettre',
      ],
    ),
    'trip': PromptText(
      'la personne qui a effectué le déplacement professionnel',
      'un rapport de déplacement professionnel (出張報告書)',
      [
        'Déplacement – tableau : Destination | Dates | Voyageurs | Objectif',
        'Résultats principaux – 2–3 phrases',
        'Visites – tableau : Organisation, personnes | Contenu | Résultat',
        'Observations et propositions',
        _next,
      ],
    ),
    'logic': PromptText(
      "spécialiste de l'analyse d'arguments",
      'une analyse logique de la réunion',
      [
        'Résumé et note de logique – de 0 à 10, expliquée en 2–4 phrases',
        'Arguments principaux – tableau : Qui | Affirmation | Preuves | Évaluation (solide/faible/sans appui)',
        'Contradictions et erreurs de raisonnement – tableau : Heure | Contenu | Pourquoi',
        'Informations manquantes et questions ouvertes',
        'Recommandations – numérotées',
      ],
      "Accompagne chaque remarque de l'heure et d'une courte citation exacte.",
    ),
    'visit': PromptText(
      'responsable commercial(e)',
      "un rapport d'entretien commercial (商談報告書)",
      [
        'Résultat et probabilité de conclure – haute/moyenne/basse, et pourquoi',
        'Client – tableau : Entreprise | Personnes, fonctions | Qui décide | Budget | Pour quand',
        "Besoins et problèmes – tableau : Besoin | Ce qu'a dit le client | Importance",
        'Questions, doutes et réponses – tableau : Question | Réponse donnée | À compléter',
        'Concurrents mentionnés',
        _next,
      ],
    ),
    'proposal': PromptText(
      'consultant(e) en solutions',
      'une proposition pour le client (提案書)',
      [
        'Notre compréhension de vos besoins',
        'Solution proposée – tableau : Problème | Solution | Bénéfice',
        'Périmètre et calendrier – tableau : Phase | Contenu | Durée',
        'Coût – tableau : Poste | Montant | Remarque',
        'Prochaines étapes',
      ],
      'Le client lira ce document : aucun commentaire interne. Écris "à confirmer" pour les prix ou engagements que personne n\'a mentionnés.',
    ),
    'negotiation': PromptText(
      'responsable de la négociation de contrats',
      'un rapport de négociation de contrat',
      [
        'Situation générale – 2–3 phrases',
        "Comparaison des conditions – tableau : Clause | Notre côté | L'autre côté | État (convenu/ouvert/désaccord)",
        'Concessions – tableau : Partie | Concession | En échange de',
        'Risques à faire vérifier par un avocat ou un supérieur',
        'Plan pour le prochain tour',
      ],
      "N'écris jamais une politesse ou une promesse vague comme s'il s'agissait d'un accord.",
    ),
    'complaint': PromptText(
      'responsable du service client',
      'un rapport de réclamation (クレーム報告書)',
      [
        'Données – tableau : Client | Produit ou service | Date | Gravité',
        'Déroulement – tableau : Heure | Fait',
        'Cause – confirmée et possible',
        'Mesures – tableau : Immédiate | Durable | Responsable | Échéance',
        'Réponse au client',
      ],
      "Distingue les faits des suppositions ; n'accuse personne nommément.",
    ),
    'marketing': PromptText(
      'responsable marketing',
      'un rapport de réunion marketing',
      [
        'Objectif et conclusion – 2–3 phrases',
        'Résultats actuels – tableau : Indicateur | Réel | Objectif',
        'Public et message – tableau : Public | Besoin | Message',
        'Plan – tableau : Canal | Contenu | Budget | Responsable | Échéance',
        'Idées pas encore tranchées',
      ],
    ),
    'partnership': PromptText(
      'responsable des partenariats',
      'un rapport sur les discussions de partenariat',
      [
        'Conclusion – à quel point les deux parties sont prêtes',
        "Parties – tableau : Organisation | Personnes, fonctions | Ce qu'elles souhaitent",
        'Coopération – tableau : Point | Ce que fait la partie A | Ce que fait la partie B | État',
        'Conditions et coûts',
        'Écarts restant à discuter',
        _next,
      ],
    ),
    'production': PromptText(
      'responsable de production',
      'un rapport de réunion de production (生産会議)',
      [
        'Situation générale – 2–3 phrases',
        'Production – tableau : Produit, ligne | Prévu | Réel | Écart | Raison',
        'Problèmes selon QCDS – tableau : Qualité, coût, délai, sécurité | Problème | Contre-mesure',
        'Ressources (4M) – personnes, machines, matières, méthode',
        _next,
      ],
    ),
    'cause': PromptText(
      'ingénieur(e) qualité',
      'un rapport sur la cause racine et les actions correctives (なぜなぜ分析・是正処置)',
      [
        'Problème – tableau : Quoi | Où | Quand | Quantité | Impact',
        'Mesures de confinement',
        'Les cinq pourquoi – tableau : Pourquoi 1 à 5 | Réponse | Preuve',
        'Correction et prévention – tableau : Action | Responsable | Échéance | Mode de vérification',
        'Application ailleurs (横展開)',
      ],
      'La chaîne des pourquoi n\'utilise que ce qui a été dit ; marque "hypothèse" chaque étape supposée.',
    ),
    'a3': PromptText(
      'responsable de la résolution de problèmes selon la méthode Toyota',
      'un rapport A3 de résolution de problème',
      [
        'Contexte',
        'Situation actuelle – avec des chiffres',
        'Objectif',
        'Analyse des causes',
        'Contre-mesures – tableau : Cause | Contre-mesure',
        'Plan – tableau : Tâche | Responsable | Échéance',
        'Résultats et suivi',
      ],
      'Le tout sur une page paysage à deux colonnes : rubriques 1–4 à gauche, 5–7 à droite.',
    ),
    'kaizen': PromptText(
      "responsable de l'équipe d'amélioration",
      'une proposition Kaizen (改善提案書)',
      [
        'Amélioration et effet attendu – 1–2 phrases',
        'Avant et après – tableau : Point | Avant (改善前) | Après (改善後)',
        'Effet – tableau : Temps, coût, qualité, sécurité | Amélioration',
        'Coût et conditions',
        _next,
      ],
    ),
    'safety': PromptText(
      'responsable de la sécurité au travail',
      'un compte rendu de réunion de sécurité (KY・危険予知)',
      [
        'Travail et zone',
        'Dangers – tableau : Danger | Ce qui pourrait arriver | Niveau (haut/moyen/bas) | Mesure | Responsable',
        'Accidents et presque-accidents (ヒヤリハット) – mentionnés pendant la réunion',
        "Objectif d'action du jour – 1 phrase",
        'Présence – tableau : Nom | Signature',
      ],
    ),
    'site': PromptText(
      'chef(fe) de chantier',
      'un compte rendu de réunion de chantier (工事打合せ簿)',
      [
        'Chantier – tableau : Nom | Lot | Parties présentes',
        'Avancement – tableau : Lot | Prévu | Réel | Raison du retard',
        'Demandes et réponses – tableau : De | Contenu | Réponse | Échéance',
        'Modifications de conception et coûts supplémentaires',
        'Sécurité et qualité',
        _next,
      ],
    ),
    'progress': PromptText(
      'chef(fe) de projet',
      "un rapport d'avancement du projet (進捗報告書)",
      [
        'État général – 🟢 dans les temps, 🟡 attention, 🔴 en retard ; et pourquoi',
        'Avancement – tableau : Point | Prévu | Réel | État',
        'Problèmes (課題) – tableau : Problème | Impact | Mesure | Responsable | Échéance',
        'Risques – tableau : Risque | Probabilité | Prévention',
        'Prochains jalons et décisions nécessaires',
      ],
    ),
    'requirements': PromptText(
      'analyste des exigences',
      "un document d'exigences (要件定義書)",
      [
        "Objectif et périmètre – ce qui est inclus et ce qui ne l'est pas",
        'Utilisateurs et processus actuel',
        'Exigences fonctionnelles – tableau : ID | Exigence | Qui en a besoin | Priorité (obligatoire/souhaitable/facultatif)',
        'Autres exigences – vitesse, sécurité, exploitation',
        'Contraintes et hypothèses',
        "Questions pour le client – tableau : Question | Pourquoi c'est important | Échéance",
      ],
    ),
    'incident': PromptText(
      "ingénieur(e) d'exploitation",
      "un rapport d'incident système (障害報告書)",
      [
        'Résumé – tableau : Début | Rétablissement | Étendue | Gravité',
        'Chronologie – tableau : Heure | Fait | Traité par',
        'Cause directe et cause racine',
        'Mesures – tableau : Temporaire | Permanente | Responsable | Échéance',
        'Information des clients et utilisateurs',
      ],
    ),
    'interview': PromptText(
      'responsable du recrutement',
      "une grille d'évaluation d'entretien (面接評価シート)",
      [
        'Candidat(e) – tableau : Nom | Poste | Expérience | Disponible à partir du',
        "Évaluation – tableau : Critère | Note 1–5 | Réponse sur laquelle elle s'appuie",
        'Points forts et points à approfondir',
        'Souhaits de la personne candidate – salaire, conditions',
        'Résultat suggéré et étape suivante',
      ],
      "Évalue uniquement selon le poste ; n'utilise jamais l'âge, le sexe, la situation familiale, l'origine, la religion ni la santé. Le résultat est une suggestion : la personne qui mène l'entretien décide.",
    ),
    'one_on_one': PromptText(
      'responsable direct(e)',
      "un compte rendu d'entretien individuel (1on1面談記録)",
      [
        'Points principaux – 2–3 phrases',
        "Ce qui s'est bien passé",
        'Difficultés et soutien – tableau : Difficulté | Soutien | Qui',
        'Objectifs et développement – tableau : Objectif | Premier pas | Échéance',
        'Pour la prochaine fois',
      ],
      'Ton respectueux ; écris ce qui a été dit, sans supposer de sentiments.',
    ),
    'training': PromptText(
      'responsable de la formation',
      'un rapport de formation (研修報告書)',
      [
        'Formation – tableau : Nom | Intervenant(e) | Participants | Objectif',
        'Contenu – tableau : Partie | Points clés',
        'Questions et réponses – tableau : Question | Réponse',
        "Ce qui a été appris et comment l'appliquer au travail",
        'Suggestions pour la prochaine formation',
      ],
    ),
    'lecture': PromptText(
      "assistant(e) d'enseignement",
      'des notes de cours pour réviser',
      [
        'Le cours en 3 phrases',
        'Notions – tableau : Terme | Explication | Exemple donné',
        "Plan du cours – avec l'heure",
        'Devoirs et dates de remise',
        'Auto-évaluation – 5 questions avec réponses',
      ],
      'Reste fidèle à ce qui a été enseigné ; marque "ajouté" tout ce que tu ajoutes.',
    ),
    'health': PromptText(
      'secrétaire médical(e)',
      'une note de consultation au format SOAP',
      [
        "S – Ce qu'a dit le patient",
        'O – Examen et mesures – tableau : Point | Résultat',
        'A – Évaluation du professionnel',
        'P – Plan – tableau : Médicament ou action | Comment | Suivi',
        'Consignes et questions en suspens',
      ],
      'Ne pose jamais de diagnostic et n\'ajoute ni médicament ni dose. Signale par ⚠ un nom ou une dose douteux. Termine par : "Brouillon, à confirmer par le professionnel".',
    ),
    'legal': PromptText(
      'assistant(e) juridique',
      'un résumé de la consultation juridique',
      [
        'Question posée – 2–3 phrases',
        "Faits dans l'ordre – tableau : Date | Fait | Preuve",
        'Conseils donnés – tableau : Question | Conseil | Certitude',
        'Documents manquants',
        'Délais importants et prochaines étapes – tableau : Tâche | Responsable | Échéance',
      ],
      'Écris uniquement ce qui a été dit ; n\'ajoute jamais une loi de toi-même. Marque chaque loi citée "à vérifier".',
    ),
    'finance': PromptText(
      'analyste financier/ère',
      'un rapport financier et budgétaire',
      [
        'Conclusion – 2–3 phrases',
        'Chiffres clés – tableau : Poste | Prévu | Réel | Écart',
        'Raisons des écarts',
        'Dépenses à approuver – tableau : Poste | Montant | Motif | Quand',
        'Risques de trésorerie',
        _next,
      ],
      'Garde chaque chiffre tel qu\'il a été dit, avec unité et période. Marque ce que tu calcules "calculé à partir de" ; signale les chiffres qui ne concordent pas.',
    ),
    'realestate': PromptText(
      'conseiller/ère immobilier/ère',
      'un rapport de conseil et de visite immobilière',
      [
        'Besoins du client – tableau : Secteur | Type | Surface | Budget | Quand',
        'Biens visités – tableau : Adresse | Prix | Avantages | Inconvénients | Réaction du client',
        'Points juridiques et financiers à vérifier',
        "Niveau d'intérêt et raisons",
        _next,
      ],
    ),
    'event': PromptText(
      "membre du secrétariat de l'événement",
      "un rapport de séminaire ou d'événement",
      [
        'Résumé – 3–5 phrases',
        'Interventions – tableau : Intervenant(e) | Sujet | Message principal',
        "Citations – mots exacts, avec l'heure",
        'Questions et réponses – tableau : Question | Réponse',
        'Enseignements et prochaines étapes',
      ],
    ),
  },
);
