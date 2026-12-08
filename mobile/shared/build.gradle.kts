import org.jetbrains.kotlin.gradle.plugin.mpp.KotlinNativeTarget
import org.gradle.api.artifacts.VersionCatalogsExtension
import java.util.Properties
import java.io.File

plugins {
    alias(libs.plugins.kotlin.multiplatform)
    alias(libs.plugins.android.kotlin.multiplatform.library)
    alias(libs.plugins.kotlin.compose.compiler)
    alias(libs.plugins.compose.multiplatform)
    alias(libs.plugins.kover)
}

val xcodeAvailable = if (System.getProperty("os.name").contains("Mac", ignoreCase = true)) {
    val xcrun = System.getenv("PATH").orEmpty()
        .split(File.pathSeparator)
        .map { File(it, "xcrun") }
        .firstOrNull { it.isFile && it.canExecute() }
    if (xcrun == null) {
        providers.provider { false }
    } else {
        providers.exec {
            commandLine(xcrun.absolutePath, "xcodebuild", "-version")
            isIgnoreExitValue = true
        }.result.map { it.exitValue == 0 }
    }
} else {
    providers.provider { false }
}
val androidVersions = extensions.getByType<VersionCatalogsExtension>().named("libs")
val compileSdkApiLevel = androidVersions.findVersion("android-compile-sdk").get().requiredVersion.toInt()
val compileSdkMinorApiLevel = androidVersions.findVersion("android-compile-sdk-minor").get().requiredVersion.toInt()

kotlin {
    android {
        namespace = "com.uiptv.mobile.shared"
        compileSdk {
            version = release(compileSdkApiLevel) {
                minorApiLevel = compileSdkMinorApiLevel
            }
        }
        minSdk = libs.versions.android.min.sdk.get().toInt()

        withHostTestBuilder {}
        withDeviceTestBuilder {
            sourceSetTreeName = "test"
        }
    }

    val enableIosTargets = providers.gradleProperty("uiptv.enableIosTargets")
        .map(String::toBoolean)
        .orElse(xcodeAvailable)
        .get()

    if (enableIosTargets) {
        iosArm64()
        iosSimulatorArm64()
    }

    targets.withType<KotlinNativeTarget>().configureEach {
        binaries.framework {
            baseName = "UiptvMobileShared"
            isStatic = true
        }
    }

    jvmToolchain(17)

    // The baseline SQL is the single schema artifact both platforms already share: core loads it from the
    // classpath and androidApp repackages it as an asset. It drives both the generated mirror below and
    // UiptvSyncSchemaBaselineContractTest, so schema drift fails the build instead of surfacing at restore time.
    sourceSets {
        commonTest {
            resources.srcDir("../../core/src/main/resources")
        }
    }

    // Generates UiptvGeneratedSchema.kt from 0000_baseline.sql. Keeping the Android column list derived
    // rather than hand-written means adding a column to the baseline propagates to the cross-platform
    // contract on its own; the contract test still re-derives the list and fails if this output is stale.
    // rootProject is mobile/, so the repository root (which owns core/) is two levels up.
val repoRoot = layout.projectDirectory.dir("../../").asFile
val baselineFile = file("$repoRoot/core/src/main/resources/db/migrations/0000_baseline.sql")
val migrationsList = file("$repoRoot/core/src/main/resources/db/migrations/migrations.txt")
val generatedSchemaFile =
    layout.projectDirectory.file("src/commonMain/kotlin/com/uiptv/mobile/shared/db/UiptvGeneratedSchema.kt")
val generatedMobileMessagesDir = layout.buildDirectory.dir("generated/mobileMessages/commonMain/kotlin")
val generatedMobileMessagesFile = generatedMobileMessagesDir.map {
    it.file("com/uiptv/mobile/shared/i18n/MobileMessages.kt")
}
val generatedMetadataPolicyDir = layout.buildDirectory.dir("generated/metadataPolicy/androidMain/kotlin")
val metadataPolicyFile = file("$repoRoot/core/src/main/resources/metadata/channel-extra-fields.properties")
val generateMetadataPolicy = tasks.register("generateChannelMetadataPolicy") {
    inputs.file(metadataPolicyFile)
    outputs.dir(generatedMetadataPolicyDir)
    doLast {
        val policy = Properties().apply { metadataPolicyFile.inputStream().use { load(it) } }
        val source = buildString {
            appendLine("package com.uiptv.mobile.shared.cache")
            appendLine("// Generated from the shared desktop import policy. Do not edit.")
            appendLine("internal object ChannelMetadataFields {")
            for (group in listOf("channel", "episode", "episodeInfo")) {
                val fields = policy.getProperty(group).split(',').joinToString(", ") { "\"$it\"" }
                appendLine("    val $group = listOf($fields)")
            }
            appendLine("}")
        }
        generatedMetadataPolicyDir.get().file("com/uiptv/mobile/shared/cache/ChannelMetadataFields.kt").asFile.apply {
            parentFile.mkdirs()
            writeText(source)
        }
    }
}
val mobileMessageKeys = listOf(
    "mobileAccountsTitle", "mobileAccountsSubtitle", "mobileAccountTypeStalkerPortal",
    "mobileAccountStalkerDescription", "mobileAccountTypeXtremeApi", "mobileAccountXtremeDescription",
    "mobileAccountTypeM3uPlaylist", "mobileAccountM3uDescription", "mobileAccountNoCatalogue",
    "mobileAccountTypeLabel", "mobileAccountNoMacAddresses", "mobileAccountMacAddress",
    "mobileAccountSelectMacAddress", "mobileAccountNoCredentials", "mobileAccountCredentialsLabel",
    "mobileAccountSelectCredentials", "mobileAccountNoMatchingTimezones", "mobileAddAccount",
    "mobileCountLiveCategorySingular", "mobileCountLiveCategoryPlural",
    "mobileCountChannelSingular", "mobileCountChannelPlural",
    "mobileCountMovieCategorySingular", "mobileCountMovieCategoryPlural",
    "mobileCountMovieSingular", "mobileCountMoviePlural",
    "mobileCountSeriesCategorySingular", "mobileCountSeriesCategoryPlural",
    "mobileCountSeriesSingular", "mobileCountSeriesPlural",
    "mobileCountEpisodeSingular", "mobileCountEpisodePlural", "epgMobileNoGuide",
    "epgMobileSourceUnavailable",
    "autoWatching", "autoSeasonNumber", "autoEpisodeNumber", "autoCouldNotPlayVideoUnsupportedFormatOrNetworkError",
    "autoRetryingStream", "autoFailedToReconnectAfter5Attempts", "commonSearch", "autoManageMACAddresses",
    "configEnableEpg", "epgEnablePlaybackOnly", "epgMobilePlaybackOnlyNeedsEpg",
    "configGlobalEpgSource", "configEpgRefreshInterval", "configEpgRefreshIntervalHelp",
    "epgOpenGuide", "configSelectStreamingPlayer", "epgMobileSourcesSyncHelp", "epgMobileSourcesLoadFailed",
    "epgMobileSettingSaveFailed", "epgMobileModeSaveFailed", "epgMobileSourcesSaved",
    "epgMobileSourcesSaveFailed", "epgMobileSaveSources", "epgAdvancedSettings",
    "epgMobileHideAdvanced", "epgMobileMaintenance", "epgMobileCacheDescription",
    "configClearCache", "epgMobileCacheCleared", "epgMobileCacheClearFailed", "epgLoading",
    "epgNow", "epgNext", "epgSourceStale", "epgSourceUnavailable", "epgNoGuide",
    "epgProgrammeDetails", "epgMobileProgrammeGuide", "commonClose", "epgCloseGuide", "epgMobileNoProgrammeNow",
    "epgMobileMemoryPressure", "epgSourceTooLarge", "epgSourceProgrammeLimit", "epgSourceInvalid",
    "playerSwitchToHardwareDecode", "playerSwitchToSoftwareDecode", "playerAccelerationSwitchFailed",
    "mobileEmbeddedOutputTitle", "mobileEmbeddedOutputDescription", "mobileEmbeddedOutputDirect",
    "mobileEmbeddedOutputDirectDescription", "mobileEmbeddedOutputGpu", "mobileEmbeddedOutputGpuDescription",
    "mobileEmbeddedOutputNextStream", "mobileEmbeddedOutputSaveFailed", "mobileChooseFavoriteCategory",
    "mobileMpvBufferTitle", "mobileMpvBufferNotice", "mobileMpvCacheEnabled", "mobileMpvCacheSeconds",
    "mobileMpvReadAheadSeconds", "mobileMpvPauseOnUnderrun", "mobileMpvPrebufferAtStart", "mobileMpvRecoverySeconds",
    "mobileMpvForwardMemory", "mobileMpvBackMemory", "mobileMpvStreamBuffer", "mobileMpvBufferSaveFailed",
    "mobileMpvHlsQuality", "mobileMpvHlsQualityDefault", "mobileMpvHlsQualityMax", "mobileMpvHlsQualityMin",
    "configVlcResetDefaults", "autoCancel", "mobileMpvBufferResetConfirmTitle", "mobileMpvBufferResetConfirmBody",
    "autoFavoritesTitle", "autoFavoritesEmptyDetail", "autoRecentItemsEmptyDetail", "autoFavoriteRemoved",
    "autoUnableToUpdateFavorite", "autoUnableToRemoveFavorite", "autoUnableToOpenItem",
    "autoAddFavoriteDescription", "autoRemoveFavoriteDescription", "autoNoBookmarksFound", "autoRemoveBookmark",
    "autoUnableToLoadBookmarks", "reloadCacheDisabledSkipping", "mobileSettingsProTitle",
    "reloadNoCategoriesFoundCacheKept", "reloadNoChannelsLoaded", "reloadHandshakeFailed",
    "reloadLiveTvGetAllChannelsFailedForStalker", "reloadModeCategoriesCount",
    "categoryTabVideoOnDemand", "categoryTabTvSeries",
    "reloadStalkerLoginRequired", "reloadStalkerLoginRejected", "reloadStalkerAccountBlocked", "reloadStalkerDeviceConflict",
    "mobileSettingsProDescription", "mobileDesktopSyncHttpsTitle", "mobileDesktopSyncHttpsHelp",
    "mobileProActiveTitle", "mobileProUpgradeTitle", "mobileProActiveBody",
    "mobileProUpgradeBody", "mobileProUpgradePrice", "mobileProUpgradeButton", "mobileProRestoreButton",
    "mobileProRestoreAccessibility", "mobileProBillingUnavailable", "mobileProNotAvailable",
    "mobileProOpeningPurchase", "mobileProPurchaseFailed", "mobileProRestored", "mobileProNotFound",
    "configDarkTheme", "commonLight", "commonDark", "commonSystem", "configAccentColor",
    "configAccentBlue", "configAccentPurple", "configAccentPink", "configAccentRed",
    "configAccentOrange", "configAccentYellow", "configAccentGreen", "configAccentGraphite",
    "configImportDatabaseSuccess", "configImportDatabaseFailed",
    "mobileEmbeddedBackendTitle", "mobileEmbeddedBackendAuto", "mobileEmbeddedBackendMpv",
    "mobileEmbeddedBackendExo", "mobileEmbeddedBackendSaveFailed"
)

val generateUiptvSchemaMirror = tasks.register("generateUiptvSchemaMirror") {
    description = "Generates UiptvGeneratedSchema.kt from core/src/main/resources/db/migrations/0000_baseline.sql"
    group = "build"

    inputs.file(baselineFile)
    inputs.file(migrationsList)
    outputs.file(generatedSchemaFile)

    doLast {
        val sql = baselineFile.readText()
            val tables = LinkedHashMap<String, String>()
            val header = Regex(
                """CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?["`\[]?(\w+)["`\]]?\s*\(""",
                RegexOption.IGNORE_CASE
            )
            var cursor = 0
            while (cursor < sql.length) {
                val match = header.find(sql, cursor) ?: break
                val open = match.range.last
                var depth = 0
                var quote: Char? = null
                var i = open
                while (i < sql.length) {
                    val ch = sql[i]
                    when {
                        quote != null -> if (ch == quote) quote = null
                        ch == '\'' || ch == '"' || ch == '`' -> quote = ch
                        ch == '(' -> depth++
                        ch == ')' -> {
                            depth--
                            if (depth == 0) break
                        }
                    }
                    i++
                }
                require(i < sql.length) { "Unbalanced parentheses in $baselineFile at $open" }
                tables[match.groupValues[1]] = sql.substring(open + 1, i)
                cursor = i + 1
            }

            fun columnsOf(table: String): List<String> {
                val entries = mutableListOf<String>()
                val current = StringBuilder()
                var depth = 0
                var quote: Char? = null
                for (ch in tables.getValue(table)) {
                    when {
                        quote != null -> {
                            current.append(ch)
                            if (ch == quote) quote = null
                        }
                        ch == '\'' || ch == '"' || ch == '`' -> {
                            quote = ch
                            current.append(ch)
                        }
                        ch == '(' -> { depth++; current.append(ch) }
                        ch == ')' -> { depth--; current.append(ch) }
                        ch == ',' && depth == 0 -> { entries.add(current.toString()); current.setLength(0) }
                        else -> current.append(ch)
                    }
                }
                if (current.isNotBlank()) entries.add(current.toString())
                return entries.mapNotNull { entry ->
                    val first = entry.trim().split(Regex("\\s+")).firstOrNull { it.isNotEmpty() }
                        ?: return@mapNotNull null
                    if (first.uppercase() in setOf("PRIMARY", "FOREIGN", "UNIQUE", "CHECK", "CONSTRAINT", "KEY")) {
                        null
                    } else {
                        first.trim('"', '`', '[', ']')
                    }
                }
            }

            val schemaVersion = migrationsList.readLines()
                .map { it.trim() }
                .last { it.isNotEmpty() && !it.startsWith("#") }
                .substringBefore('_')
                .removeSuffix(".sql")

            fun listOf(name: String, values: List<String>): String =
                values.joinToString(separator = ",\n", prefix = "    val $name: List<String> = listOf(\n", postfix = "\n    )") { "        \"$it\"" }

            generatedSchemaFile.asFile.writeText(
                """
                |package com.uiptv.mobile.shared.db
                |
                |/**
                | * GENERATED FILE - DO NOT EDIT.
                | *
                | * Produced by the `generateUiptvSchemaMirror` Gradle task in `mobile/shared/build.gradle.kts`
                | * from `core/src/main/resources/db/migrations/0000_baseline.sql`.
                | *
                | * `0000_baseline.sql` is the single schema artifact both platforms share: core loads it from the
                | * classpath and androidApp repackages it as an asset. Generating the mirror from it means a new
                | * column reaches the Android contract by adding one `ALTER TABLE` to the baseline, instead of
                | * by editing this file and any other declaration and hoping every copy stays in step.
                | *
                | * Regenerate with:
                | *   ./gradlew :shared:generateUiptvSchemaMirror
                | *
                | * `UiptvSyncSchemaBaselineContractTest` re-derives the same list from the baseline and fails
                | * the build if this file is stale, so a hand edit cannot survive CI either.
                | */
                |internal object UiptvGeneratedSchema {
                |    const val SCHEMA_VERSION: String = "$schemaVersion"
                |
                |    /** Configuration columns, in `0000_baseline.sql` declaration order. */
                |${listOf("configurationColumns", columnsOf("Configuration"))}
                |
                |    /** Every table declared by the baseline, which is also the set that must survive a restore. */
                |${listOf("baselineTables", tables.keys.sorted())}
                |}
                |
                """.trimMargin()
            )
            logger.lifecycle("Generated ${generatedSchemaFile.asFile.name} (schema $schemaVersion, ${tables.size} tables)")
        }
    }

val generateMobileMessages = tasks.register("generateMobileMessages") {
    description = "Generates mobile UI messages from the shared translated property bundles"
    group = "build"

    val messagesDirectory = file("$repoRoot/core/src/main/resources/i18n")
    inputs.files(fileTree(messagesDirectory) { include("messages*.properties") })
    inputs.property("messageKeys", mobileMessageKeys)
    outputs.file(generatedMobileMessagesFile)

    doLast {
        val bundles = fileTree(messagesDirectory) { include("messages*.properties") }
            .files.sortedBy { it.name }
            .associate { file ->
                val locale = if (file.name == "messages.properties") "en"
                    else file.name.removePrefix("messages_").removeSuffix(".properties")
                val properties = Properties().also { values ->
                    file.reader(Charsets.UTF_8).use { reader -> values.load(reader) }
                }
                locale to properties
            }
        for (locale in bundles.keys) {
            val missing = mobileMessageKeys.filterNot(bundles.getValue(locale)::containsKey)
            require(missing.isEmpty()) { "$locale is missing mobile UI translations: $missing" }
        }

        fun kotlinString(value: String): String = "\"" + value
            .replace("\\", "\\\\")
            .replace("\"", "\\\"")
            .replace("\r", "\\r")
            .replace("\n", "\\n") + "\""

        val generated = buildString {
            appendLine("package com.uiptv.mobile.shared.i18n")
            appendLine()
            appendLine("import java.util.Locale")
            appendLine()
            appendLine("/** Generated from core/src/main/resources/i18n/messages_*.properties. */")
            appendLine("object MobileMessages {")
            appendLine("    private val bundles: Map<String, Map<String, String>> = mapOf(")
            bundles.forEach { (locale, properties) ->
                appendLine("        ${kotlinString(locale)} to mapOf(")
                mobileMessageKeys.forEach { key ->
                    appendLine("            ${kotlinString(key)} to ${kotlinString(properties.getProperty(key))},")
                }
                appendLine("        ),")
            }
            appendLine("    )")
            appendLine()
            appendLine("    private val languageFallbacks = mapOf(")
            appendLine("        \"ar\" to \"ar_SA\", \"bn\" to \"bn_BD\", \"de\" to \"de_DE\",")
            appendLine("        \"es\" to \"es_ES\", \"fr\" to \"fr_FR\", \"hi\" to \"hi_IN\",")
            appendLine("        \"id\" to \"id_ID\", \"it\" to \"it_IT\", \"ja\" to \"ja_JP\",")
            appendLine("        \"ko\" to \"ko_KR\", \"ml\" to \"ml_IN\", \"pa\" to \"pa_IN\",")
            appendLine("        \"pt\" to \"pt_PT\", \"ru\" to \"ru_RU\", \"ta\" to \"ta_IN\",")
            appendLine("        \"te\" to \"te_IN\", \"th\" to \"th_TH\", \"tr\" to \"tr_TR\",")
            appendLine("        \"uk\" to \"uk_UA\", \"ur\" to \"ur_PK\", \"vi\" to \"vi_VN\",")
            appendLine("        \"zh\" to \"zh_CN\"")
            appendLine("    )")
            appendLine()
            appendLine("    fun text(key: String, vararg arguments: Any?): String {")
            appendLine("        val locale = Locale.getDefault()")
            appendLine("        val exact = locale.toLanguageTag().replace('-', '_')")
            appendLine("        val languageFallback = when {")
            appendLine("            locale.language == \"zh\" && (locale.script == \"Hant\" || locale.country in setOf(\"TW\", \"HK\", \"MO\")) -> \"zh_TW\"")
            appendLine("            locale.language == \"pt\" && locale.country == \"BR\" -> \"pt_BR\"")
            appendLine("            else -> languageFallbacks[locale.language] ?: locale.language")
            appendLine("        }")
            appendLine("        val bundle = bundles[exact] ?: bundles[languageFallback] ?: bundles.getValue(\"en_US\")")
            appendLine("        var value = bundle[key] ?: key")
            appendLine("        arguments.forEachIndexed { index, argument -> value = value.replace(\"{${'$'}index}\", argument?.toString().orEmpty()) }")
            appendLine("        return value")
            appendLine("    }")
            appendLine("}")
        }
        generatedMobileMessagesFile.get().asFile.apply {
            parentFile.mkdirs()
            writeText(generated)
        }
        logger.lifecycle("Generated mobile UI messages from ${bundles.size} locale bundles")
    }
}

sourceSets.named("commonMain") {
    kotlin.srcDir(generatedMobileMessagesDir)
}
sourceSets.named("androidMain") {
    kotlin.srcDir(generatedMetadataPolicyDir)
}

    // Consumers depend on the generated mirror, so a baseline change regenerates it before compiling.
    tasks.matching { it.name.startsWith("compile") }.configureEach {
        dependsOn(generateUiptvSchemaMirror, generateMobileMessages, generateMetadataPolicy)
    }

    sourceSets {
        commonMain.dependencies {
            implementation(libs.compose.runtime)
            implementation(libs.compose.foundation)
            implementation(libs.compose.material3)
            implementation(libs.compose.material.icons.extended)
            implementation(libs.kotlinx.coroutines.core)
        }
        androidMain.dependencies {
            implementation(libs.androidx.datastore.preferences)
            implementation(libs.androidx.work.runtime.ktx)
            implementation(libs.kotlinx.coroutines.android)
            implementation(libs.okhttp)
        }
        commonTest.dependencies {
            implementation(libs.kotlin.test)
        }
    }
}

// Android's host-test stub does not implement org.json methods. Use the JVM
// implementation so metadata-service tests can exercise the real parser.
dependencies.add("androidHostTestImplementation", "org.json:json:20260814")

kover {
    reports {
        filters {
            // Kover only counts JVM/local unit tests for KMP/Android. Keep this gate on
            // shared mobile logic that can run on the host; Android framework and Compose
            // UI glue still need device/Compose tests, which Kover does not merge here.
            includes {
                classes(
                    "com.uiptv.mobile.shared.accounts.AccountCacheSummary",
                    "com.uiptv.mobile.shared.accounts.MobileAccount",
                    "com.uiptv.mobile.shared.accounts.MobileAccountType",
                    "com.uiptv.mobile.shared.browse.BrowseAccountOption",
                    "com.uiptv.mobile.shared.browse.BrowseMode",
                    "com.uiptv.mobile.shared.browse.MobileBookmark",
                    "com.uiptv.mobile.shared.browse.MobileBookmarkCategory",
                    "com.uiptv.mobile.shared.browse.MobileBrowseCategory",
                    "com.uiptv.mobile.shared.browse.MobileBrowseItem",
                    "com.uiptv.mobile.shared.browse.MobileBrowseSnapshot",
                    "com.uiptv.mobile.shared.browse.MobileWatchingNowEpisode",
                    "com.uiptv.mobile.shared.browse.MobileWatchingNowItem",
                    "com.uiptv.mobile.shared.cache.CacheRefreshAction",
                    "com.uiptv.mobile.shared.cache.CacheRefreshJobRequest",
                    "com.uiptv.mobile.shared.cache.CacheRefreshJobState",
                    "com.uiptv.mobile.shared.cache.CacheRefreshJobStatus",
                    "com.uiptv.mobile.shared.db.DatabaseSyncReport",
                    "com.uiptv.mobile.shared.db.MigrationDirective*",
                    "com.uiptv.mobile.shared.db.TableSyncResult",
                    "com.uiptv.mobile.shared.db.UiptvMigrationSql",
                    "com.uiptv.mobile.shared.db.UiptvSchemaInfo",
                    "com.uiptv.mobile.shared.db.UiptvSyncSchema",
                    "com.uiptv.mobile.shared.playback.MobilePlaybackKt",
                    "com.uiptv.mobile.shared.playback.PlaybackLaunchResult",
                    "com.uiptv.mobile.shared.playback.PlaybackTarget",
                    "com.uiptv.mobile.shared.playback.PlayerChoice",
                    "com.uiptv.mobile.shared.settings.AndroidFilterSettings",
                    "com.uiptv.mobile.shared.settings.AndroidOnlyPreferenceKeys",
                    "com.uiptv.mobile.shared.settings.AndroidPlayerPreference",
                    "com.uiptv.mobile.shared.settings.AndroidPreferenceSnapshot",
                    "com.uiptv.mobile.shared.settings.BackupRestoreResult",
                    "com.uiptv.mobile.shared.settings.MobileBackupArchive",
                    "com.uiptv.mobile.shared.settings.PlayerPreference",
                    "com.uiptv.mobile.shared.settings.RemoteEndpointPreference",
                    "com.uiptv.mobile.shared.sync.ConfigurationSyncProfile",
                    "com.uiptv.mobile.shared.sync.PullFromDesktopSyncUseCase",
                    "com.uiptv.mobile.shared.sync.RemoteSyncContractsKt",
                    "com.uiptv.mobile.shared.sync.RemoteSyncDirection",
                    "com.uiptv.mobile.shared.sync.RemoteSyncOptions",
                    "com.uiptv.mobile.shared.sync.RemoteSyncProgress",
                    "com.uiptv.mobile.shared.sync.RemoteSyncProgressStep",
                    "com.uiptv.mobile.shared.sync.RemoteSyncPullResult",
                    "com.uiptv.mobile.shared.sync.RemoteSyncRequest",
                    "com.uiptv.mobile.shared.sync.RemoteSyncSessionState",
                    "com.uiptv.mobile.shared.sync.RemoteSyncStatus"
                )
            }
            excludes {
                classes(
                    "com.uiptv.mobile.shared.accounts.Android*",
                    "com.uiptv.mobile.shared.browse.Android*",
                    "com.uiptv.mobile.shared.cache.Android*",
                    "com.uiptv.mobile.shared.db.Android*",
                    "com.uiptv.mobile.shared.settings.AndroidDataStore*",
                    "com.uiptv.mobile.shared.settings.AndroidSQLite*",
                    "com.uiptv.mobile.shared.sync.Android*",
                    "com.uiptv.mobile.shared.ui.*"
                )
            }
        }
        verify {
            rule("mobile shared Kotlin line coverage") {
                minBound(80)
            }
        }
    }
}
