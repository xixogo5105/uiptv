package com.uiptv.mobile.shared.sync

import com.uiptv.mobile.shared.db.AndroidSQLiteSnapshotSyncApplier
import com.uiptv.mobile.shared.settings.AndroidPreferencesRepository
import com.uiptv.mobile.shared.settings.MobileBackupArchive
import com.uiptv.mobile.shared.logging.AndroidAppLog
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import java.io.File
import java.security.SecureRandom
import java.util.zip.ZipInputStream
import android.util.Base64

class AndroidRemoteSyncPullService(
    private val client: RemoteSyncClient,
    private val snapshotApplier: AndroidSQLiteSnapshotSyncApplier,
    private val preferences: AndroidPreferencesRepository,
    private val epochSeconds: () -> Long = { System.currentTimeMillis() / 1000L }
) {
    private companion object {
        const val LOG_TAG = "UIPTVRemoteSync"
    }

    suspend fun checkConnection(host: String, port: Int, lanAccessKey: String = ""): Boolean {
        preferences.saveRemoteEndpoint(host, port)
        val baseUrl = buildRemoteSyncBaseUrl(host, port)
        configureTrustedCertificate(baseUrl)
        return client.health(baseUrl, lanAccessKey)
    }

    suspend fun trustHttpsCertificate(host: String, port: Int, fingerprint: String) {
        preferences.saveRemoteEndpoint(host, port)
        preferences.saveTrustedRemoteHttpsCertificate(host, port, fingerprint)
        (client as? AndroidRemoteSyncClient)?.setTrustedCertificateFingerprint(
            buildRemoteSyncBaseUrl(host, port),
            fingerprint
        )
    }

    suspend fun pullFromDesktop(
        host: String,
        port: Int,
        lanAccessKey: String = "",
        onProgress: (RemoteSyncProgress) -> Unit
    ): RemoteSyncPullResult {
        preferences.saveRemoteEndpoint(host, port)
        configureTrustedCertificate(buildRemoteSyncBaseUrl(host, port))
        var step = RemoteSyncProgressStep.CONNECTING
        val trackedProgress: (RemoteSyncProgress) -> Unit = { progress ->
            step = progress.step
            AndroidAppLog.i(LOG_TAG, "Remote sync progress: ${progress.step}")
            onProgress(progress)
        }
        AndroidAppLog.i(LOG_TAG, "Starting remote database sync from ${buildRemoteSyncBaseUrl(host, port)}")
        try {
            val result = if (client is AndroidRemoteSyncClient) {
                pullFromDesktopStreaming(
                    baseUrl = buildRemoteSyncBaseUrl(host, port),
                    verificationCode = createTransferSecret(),
                    lanAccessKey = lanAccessKey,
                    onProgress = trackedProgress
                )
            } else {
                PullFromDesktopSyncUseCase(client, snapshotApplier).pull(
                    baseUrl = buildRemoteSyncBaseUrl(host, port),
                    verificationCode = createTransferSecret(),
                    lanAccessKey = lanAccessKey,
                    onProgress = trackedProgress
                )
            }
            preferences.markRemoteSyncSucceeded(epochSeconds())
            preferences.setFirstRunCompleted(true)
            AndroidAppLog.i(LOG_TAG, "Remote database sync completed successfully")
            return result
        } catch (ex: Throwable) {
            AndroidAppLog.e(LOG_TAG, "Remote database sync failed during $step: ${ex.message ?: ex::class.java.simpleName}", ex)
            throw ex
        }
    }

    private suspend fun configureTrustedCertificate(baseUrl: String) {
        val fingerprint = preferences.load().remoteEndpoint.trustedHttpsCertificateFingerprint
        (client as? AndroidRemoteSyncClient)?.setTrustedCertificateFingerprint(baseUrl, fingerprint)
    }

    private fun createTransferSecret(): String {
        val secret = ByteArray(16)
        SecureRandom().nextBytes(secret)
        return Base64.encodeToString(secret, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)
    }

    private suspend fun pullFromDesktopStreaming(
        baseUrl: String,
        verificationCode: String,
        lanAccessKey: String,
        onProgress: (RemoteSyncProgress) -> Unit
    ): RemoteSyncPullResult {
        val streamingClient = client as AndroidRemoteSyncClient
        onProgress(RemoteSyncProgress(RemoteSyncProgressStep.CONNECTING, verificationCode))
        check(streamingClient.health(baseUrl, lanAccessKey)) { "Remote sync server did not respond with OK status." }

        var sessionId = ""
        val transferFile = snapshotApplier.createTempTransferFile()
        var payloadFile: File? = null
        var snapshotFile: File? = null
        var keepAlive: AutoCloseable? = null
        try {
            val session = streamingClient.request(
                baseUrl = baseUrl,
                request = RemoteSyncRequest(
                    direction = RemoteSyncDirection.IMPORT_FROM_REMOTE,
                    verificationCode = verificationCode,
                    options = androidFullClonePullOptions(encryptedTransfer = false)
                ),
                lanAccessKey = lanAccessKey
            )
            sessionId = session.sessionId
            keepAlive = streamingClient.openKeepAlive(baseUrl, sessionId, verificationCode)
            onProgress(RemoteSyncProgress(RemoteSyncProgressStep.WAITING_FOR_APPROVAL, verificationCode))

            val readySession = waitForDownload(baseUrl, sessionId, verificationCode)
            sessionId = readySession.sessionId.ifBlank { sessionId }

            onProgress(RemoteSyncProgress(RemoteSyncProgressStep.DOWNLOADING, verificationCode))
            val transferBytes = streamingClient.downloadToFile(baseUrl, sessionId, verificationCode, transferFile)
            AndroidAppLog.i(LOG_TAG, "Downloaded remote sync transfer: $transferBytes bytes")
            val transferOptions = readySession.options
            onProgress(RemoteSyncProgress(RemoteSyncProgressStep.APPLYING_SYNC, verificationCode, "Preparing backup"))
            val payloadForSync = withContext(Dispatchers.IO) {
                prepareInboundPayload(transferFile, verificationCode, sessionId, transferOptions)
            }
            payloadFile = payloadForSync
            val snapshotForSync = withContext(Dispatchers.IO) {
                extractTransferSnapshot(payloadForSync, transferOptions)
            }
            snapshotFile = snapshotForSync
            AndroidAppLog.i(LOG_TAG, "Prepared remote database snapshot: ${snapshotForSync.length()} bytes")

            onProgress(RemoteSyncProgress(RemoteSyncProgressStep.APPLYING_SYNC, verificationCode, "Applying"))
            val report = snapshotApplier.applyFile(snapshotForSync, consumeSnapshotFile = true)

            onProgress(RemoteSyncProgress(RemoteSyncProgressStep.COMPLETING_REMOTE, verificationCode))
            streamingClient.complete(baseUrl, sessionId, verificationCode, success = true, message = "Remote database sync completed.")

            onProgress(RemoteSyncProgress(RemoteSyncProgressStep.FINISHED, verificationCode))
            return RemoteSyncPullResult(report, "Remote database sync completed.")
        } catch (ex: Throwable) {
            if (sessionId.isNotBlank()) {
                runCatching {
                    streamingClient.complete(
                        baseUrl,
                        sessionId,
                        transferSecret = verificationCode,
                        success = false,
                        message = ex.message ?: "Remote sync failed."
                    )
                }
            }
            throw ex
        } finally {
            keepAlive?.close()
            transferFile.delete()
            payloadFile?.takeUnless { it == transferFile }?.delete()
            snapshotFile?.takeUnless { it == payloadFile || it == transferFile }?.delete()
        }
    }

    private fun prepareInboundPayload(
        transferFile: File,
        verificationCode: String,
        sessionId: String,
        options: RemoteSyncOptions
    ): File {
        if (!options.encryptedTransfer) {
            return transferFile
        }
        val decryptedFile = snapshotApplier.createTempTransferFile(if (options.archiveTransfer) ".zip" else ".db")
        try {
            AndroidRemoteSyncTransferCipher.decrypt(transferFile, decryptedFile, verificationCode, sessionId)
            return decryptedFile
        } catch (ex: Throwable) {
            decryptedFile.delete()
            throw ex
        }
    }

    private fun extractTransferSnapshot(payloadFile: File, options: RemoteSyncOptions): File {
        if (!options.archiveTransfer) {
            return payloadFile
        }
        val snapshotFile = snapshotApplier.createTempSnapshotFile()
        try {
            var databaseFound = false
            ZipInputStream(payloadFile.inputStream().buffered()).use { zip ->
                while (true) {
                    val entry = zip.nextEntry ?: break
                    if (!entry.isDirectory && entry.name == MobileBackupArchive.DATABASE_ENTRY) {
                        snapshotFile.outputStream().use { output -> zip.copyTo(output) }
                        databaseFound = true
                    }
                    zip.closeEntry()
                }
            }
            require(databaseFound) { "Backup does not contain ${MobileBackupArchive.DATABASE_ENTRY}." }
            require(snapshotFile.length() > 0L) { "Backup database is empty." }
            return snapshotFile
        } catch (ex: Throwable) {
            snapshotFile.delete()
            throw ex
        }
    }

    private suspend fun waitForDownload(baseUrl: String, sessionId: String, transferSecret: String): RemoteSyncSessionState {
        repeat(180) {
            val state = client.status(baseUrl, sessionId, transferSecret)
            when (state.status) {
                RemoteSyncStatus.READY_FOR_DOWNLOAD,
                RemoteSyncStatus.COMPLETED -> return state
                RemoteSyncStatus.REJECTED,
                RemoteSyncStatus.FAILED,
                RemoteSyncStatus.EXPIRED -> error(state.message.ifBlank { "Remote sync was not approved." })
                RemoteSyncStatus.PENDING_APPROVAL,
                RemoteSyncStatus.APPROVED -> Unit
            }
            delay(1_000)
        }
        error("Timed out while waiting for desktop approval.")
    }
}
