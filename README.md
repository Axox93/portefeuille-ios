# Portefeuille pour iPhone

Application SwiftUI pour iOS 17 et ultérieur. Elle reprend la navigation du suivi de portefeuille Snowball avec un tableau de bord, les positions, l’activité et les courtiers.

## Courtiers

- **Trading 212 Invest ou Stocks ISA**. Dans Courtiers, saisissez une clé API et son secret avec les permissions de lecture du compte et du portefeuille. Cochez Démo si la clé vient du compte de démonstration. La connexion récupère la valeur du compte et les positions. Utilisez Actualiser ou tirez le tableau de bord vers le bas pour mettre ces données à jour. La clé reste dans le trousseau de l’iPhone. [Documentation Trading 212](https://docs.trading212.com/api/section/general-information/quickstart)
- **Revolut Invest**. Dans Revolut, téléchargez le relevé Actions CSV en anglais depuis Investir → Plus → Documents → Actions. Importez l’historique complet depuis Courtiers. L’application reconstruit les quantités nettes d’achat et de vente et affiche les dividendes importés par devise. Elle indique les lignes hors périmètre, par exemple les scissions, fusions et transferts. Les quantités peuvent alors différer de Revolut. Les avoirs Revolut ne sont pas valorisés en direct. [Aide Revolut](https://help.revolut.com/help/wealth/stocks/getting-started-with-trading/managing-your-trading-account/trading-statements/accessing-my-trading-statements-and-reports/)

## Compiler sur GitHub

Placez le contenu du projet, y compris le dossier caché `.github`, à la racine d’un dépôt. Le workflow **Compilation iPhone** se lance à chaque push ou manuellement depuis **Actions**. Il génère le projet Xcode sur macOS puis publie l’artefact `Portefeuille-iPhone-non-signe` pour vérifier la compilation.

### Installer sur un iPhone via un IPA Ad Hoc

Il faut une équipe Apple Developer et un iPhone enregistré dans le profil Ad Hoc. Créez un identifiant d’application explicite et un profil Ad Hoc associé à un certificat Apple Distribution. Exportez le certificat avec sa clé privée en P12.

Dans **Settings → Secrets and variables → Actions**, ajoutez les secrets et variables suivants.

| Type | Nom | Valeur |
| --- | --- | --- |
| Secret | `APPLE_P12_BASE64` | Contenu du fichier P12 encodé en Base64 |
| Secret | `APPLE_P12_PASSWORD` | Mot de passe du fichier P12 |
| Secret | `APPLE_PROFILE_BASE64` | Contenu du profil Ad Hoc encodé en Base64 |
| Variable | `APPLE_TEAM_ID` | Identifiant d’équipe Apple |
| Variable | `APPLE_BUNDLE_ID` | Identifiant d’application du profil |

Lancez **Actions → Compilation iPhone → Run workflow**, activez **Créer aussi un IPA signé Ad Hoc**, puis récupérez l’artefact `Portefeuille-iPhone-Ad-Hoc`. Installez l’IPA signé sur l’iPhone enregistré, par exemple avec Apple Configurator sur un Mac. [Distribution Apple sur des appareils enregistrés](https://developer.apple.com/documentation/xcode/distributing-your-app-to-registered-devices)
