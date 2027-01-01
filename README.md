# Cloud Security Engineering Lab

Laboratoire personnel pour apprendre la **sécurité cloud par l'exemple** : on écrit une infrastructure volontairement mal configurée, on la **scanne** avec un outil de sécurité, puis on apprend à reconnaître et corriger chaque faille.

> **Avertissement** : ce dépôt contient du code **volontairement vulnérable**. Ne le déploie jamais dans un compte AWS de production, ni avec de vrais identifiants sans garde-fous. Voir la section [Sécurité et précautions](#sécurité-et-précautions).

---

## Sommaire

- [Objectifs](#objectifs)
- [Structure du dépôt](#structure-du-dépôt)
- [Architecture](#architecture)
- [Prérequis](#prérequis)
- [Démarrage rapide](#démarrage-rapide)
- [Le lab `insecure`](#le-lab-insecure)
- [Résultats du scan Checkov](#résultats-du-scan-checkov)
- [Flux de travail](#flux-de-travail)
- [Sécurité et précautions](#sécurité-et-précautions)
- [Fichiers ignorés par git](#fichiers-ignorés-par-git)
- [Nettoyage](#nettoyage)

---

## Objectifs

1. Comprendre comment une mauvaise configuration cloud apparaît dans le code Infrastructure as Code (IaC).
2. Détecter automatiquement ces failles avec un scanner statique (**Checkov**).
3. Corriger chaque faille et vérifier que le scan passe.
4. Garder un historique propre et reproductible (lock file, versions épinglées, secrets exclus).

---

## Structure du dépôt

```text
cloud-security-engineering-lab/
├── .gitignore                 # Fichiers à exclure de git (état, secrets, caches)
├── .terraform-version         # Version de Terraform épinglée (1.12.2)
└── terraform/
    └── examples/
        └── insecure/          # Lab volontairement vulnérable
            ├── versions.tf            # Version de Terraform et du provider AWS
            ├── main.tf                # Ressources vulnérables
            └── .terraform.lock.hcl    # Versions exactes des providers (à versionner)
```

| Fichier | Rôle | Versionné ? |
|---|---|---|
| `versions.tf` | Contraintes de version (Terraform `~> 1.12.0`, AWS `~> 6.0`) | Oui |
| `main.tf` | Bucket S3 non sécurisé et configuration d'accès public | Oui |
| `.terraform.lock.hcl` | Empreintes exactes du provider AWS (v6.75.0) | **Oui** |
| `.terraform/` | Cache des providers téléchargés par `terraform init` | Non (ignoré) |
| `*.tfstate`, `*.tfvars` | État et variables, pouvant contenir des secrets | Non (ignoré) |
| `tfplan` | Plan binaire sauvegardé | Non (ignoré) |

---

## Architecture

Le lab ne déploie qu'une seule ressource AWS, mais la chaîne complète est la suivante.

```mermaid
flowchart LR
    A["Développeur<br/>main.tf"] --> B["terraform init<br/>télécharge le provider AWS"]
    B --> C["terraform plan<br/>calcule les changements"]
    C --> D["Checkov<br/>scan statique du code"]
    C -.->|"apply, optionnel<br/>compte de test uniquement"| E["AWS<br/>bucket S3"]
    D --> F["Rapport<br/>réussites et échecs"]
    F --> A

    classDef ok fill:#e6f4ea,stroke:#2e7d32,color:#1b5e20;
    classDef risk fill:#fdecea,stroke:#c62828,color:#b71c1c;
    class D,F ok;
    class E risk;
```

Le scan (Checkov) ne touche pas à AWS : il lit seulement le code. Le déploiement est optionnel et se fait dans un compte de test.

---

## Prérequis

| Outil | Version | Installation (macOS) |
|---|---|---|
| Terraform | 1.12.2 (épinglée dans `.terraform-version`) | `brew install tfenv` puis `tfenv install 1.12.2` |
| Checkov | récente | `pip install checkov` ou `brew install checkov` |
| AWS CLI | v2, pour le déploiement uniquement | `brew install awscli` |

Pour vérifier :

```bash
terraform version
checkov --version
```

---

## Démarrage rapide

Toutes les commandes se lancent depuis `terraform/examples/insecure/`.

```bash
cd terraform/examples/insecure

# 1. Télécharger le provider AWS aux versions du lock file
terraform init

# 2. Vérifier le formatage et la syntaxe
terraform fmt -check
terraform validate

# 3. Calculer le plan (ne crée rien)
terraform plan

# 4. Scanner le code avec Checkov
checkov -d . --compact --quiet
```

### Le plan attendu

Le plan doit annoncer **2 ressources à créer**, sans rien modifier ni détruire :

```text
Plan: 2 to add, 0 to change, 0 to destroy.
```

### Sauvegarder le plan

Un plan sauvegardé garantit que `apply` exécutera exactement ce qui a été relu :

```bash
terraform plan -out=tfplan
terraform show tfplan    # relire le plan sauvegardé
```

---

## Le lab `insecure`

### Ressources créées

```mermaid
flowchart TB
    subgraph provider["Provider AWS · région ap-southeast-1"]
        B["aws_s3_bucket.leaky<br/>karim-lab-leaky-bucket"]
        P["aws_s3_bucket_public_access_block.leaky"]
        P -->|"bucket = id"| B
    end

    classDef bad fill:#fdecea,stroke:#c62828,color:#b71c1c;
    class P bad;
```

| Ressource | Paramètre | Valeur | Effet |
|---|---|---|---|
| `aws_s3_bucket.leaky` | `bucket` | `karim-lab-leaky-bucket` | Bucket S3 dont le nom est global à AWS |
| `aws_s3_bucket_public_access_block.leaky` | `block_public_acls` | `false` | Autorise les ACL publiques |
| | `block_public_policy` | `false` | Autorise les politiques publiques |
| | `ignore_public_acls` | `false` | Ne neutralise pas les ACL publiques |
| | `restrict_public_buckets` | `false` | Ne restreint pas l'accès public |

Les quatre protections de `public_access_block` sont désactivées. C'est la faille principale du lab : le bucket peut devenir public dès qu'une politique ou une ACL le permet.

### Pourquoi les identifiants sont faux

`main.tf` utilise `access_key = "fake"` et `skip_credentials_validation = true`. Le lab **ne se connecte jamais à AWS** :

- `terraform plan` fonctionne, car il n'a pas besoin d'appels réels pour ces ressources ;
- `terraform apply` **échoue** avec ces identifiants, car AWS les refuse. Rien n'est créé dans ton compte.

Pour un vrai déploiement, voir [Déployer pour de vrai](#déployer-pour-de-vrai).

---

## Résultats du scan Checkov

Commande : `checkov -d . --compact --quiet`

```text
Passed checks: 5, Failed checks: 11, Skipped checks: 0
```

Les 11 échecs sont **attendus** : ce sont les failles que le lab doit faire remonter.

| Ressource | Check | Description |
|---|---|---|
| `public_access_block` | CKV_AWS_53 | Bloquer les ACL publiques |
| `public_access_block` | CKV_AWS_54 | Bloquer les politiques publiques |
| `public_access_block` | CKV_AWS_55 | Ignorer les ACL publiques |
| `public_access_block` | CKV_AWS_56 | Restreindre les buckets publics |
| `bucket` | CKV2_AWS_6 | Un public access block doit être attaché |
| `bucket` | CKV2_AWS_62 | Notifications d'événements activées |
| `bucket` | CKV_AWS_145 | Chiffrement KMS par défaut |
| `bucket` | CKV_AWS_144 | Réplication inter-région |
| `bucket` | CKV_AWS_21 | Versioning activé |
| `bucket` | CKV_AWS_18 | Journalisation des accès activée |
| `bucket` | CKV2_AWS_61 | Configuration de cycle de vie |

### Exercice : corriger les failles

Pour obtenir un scan propre, il faut ajouter au minimum :

```hcl
resource "aws_s3_bucket_public_access_block" "leaky" {
  bucket = aws_s3_bucket.leaky.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
```

Puis relancer `checkov` pour vérifier que les quatre premiers échecs disparaissent. Les autres (chiffrement, versioning, logs) demandent des ressources supplémentaires, ce qui en fait un bon exercice progressif.

---

## Flux de travail

```mermaid
flowchart LR
    A["Modifier le code"] --> B["fmt + validate"]
    B --> C["plan"]
    C --> D["checkov"]
    D -->|"échecs attendus<br/>ou à corriger"| A
    D -->|"scan propre"| E["git commit"]
    E --> F["Pull request<br/>vers main"]
    F --> G["Fusion"]
```

Règles du dépôt :

- Ne jamais commiter `.terraform/`, `*.tfstate`, `*.tfvars` ou `tfplan`.
- Toujours commiter `.terraform.lock.hcl` après un changement de provider.
- Ouvrir une PR plutôt que de pousser directement sur `main`.

---

## Sécurité et précautions

| Risque | Mesure |
|---|---|
| Bucket public créé par erreur | Le provider utilise de faux identifiants : `apply` échoue sans vrais identifiants |
| Fuite d'identifiants AWS | Aucun identifiant réel dans le code ; `*.tfvars` et `*.tfstate` sont ignorés |
| Coûts ou données exposées | Déploiement uniquement dans un **compte de test** dédié |
| Plan qui contient des valeurs sensibles | `tfplan` est ignoré par git |
| Versions qui dérivent | Terraform et le provider sont épinglés (`.terraform-version`, lock file) |

### Déployer pour de vrai

Si tu veux réellement créer le bucket :

1. Utiliser un **compte AWS de test** dédié, jamais le compte principal.
2. Configurer de vrais identifiants (`aws configure --profile lab`).
3. Retirer les faux identifiants de `main.tf` et utiliser le profil.
4. Vérifier que le nom `karim-lab-leaky-bucket` est libre : les noms S3 sont globaux.
5. Lancer `terraform plan -out=tfplan`, relire, puis `terraform apply tfplan`.

---

## Fichiers ignorés par git

Le `.gitignore` exclut :

- `.terraform/` : cache des providers, régénérable ;
- `*.tfstate`, `*.tfstate.*` : état Terraform, peut contenir des secrets ;
- `*.tfvars`, `*.tfvars.json` : variables, peuvent contenir des secrets ;
- `*.tfplan`, `tfplan` : plans binaires ;
- les fichiers système (`.DS_Store`) et Python (`.venv/`, `__pycache__/`).

`.terraform.lock.hcl` **n'est pas** ignoré, et doit rester versionné.

---

## Nettoyage

Après un test de déploiement, détruire les ressources pour éviter tout coût :

```bash
cd terraform/examples/insecure
terraform destroy
```

Supprimer les fichiers locaux générés :

```bash
rm -rf .terraform tfplan
```

> Le fichier `.terraform.lock.hcl` se supprime aussi si tu veux repartir de zéro, mais il doit alors être recréé par `terraform init` et recommité.
