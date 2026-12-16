package com.uiptv.mobile.android

import android.app.Activity
import android.app.Application
import android.os.Bundle
import android.os.SystemClock
import com.google.android.gms.ads.AdActivity
import com.google.android.gms.ads.AdError
import com.google.android.gms.ads.AdRequest
import com.google.android.gms.ads.FullScreenContentCallback
import com.google.android.gms.ads.LoadAdError
import com.google.android.gms.ads.MobileAds
import com.google.android.gms.ads.interstitial.InterstitialAd
import com.google.android.gms.ads.interstitial.InterstitialAdLoadCallback
import com.google.android.ump.ConsentInformation
import com.google.android.ump.ConsentRequestParameters
import com.google.android.ump.UserMessagingPlatform
import com.uiptv.mobile.shared.ads.AdCooldownPolicy
import com.uiptv.mobile.shared.ads.AdExposure
import com.uiptv.mobile.shared.logging.AndroidAppLog
import com.uiptv.mobile.shared.playback.MobilePlaybackIndicator
import com.uiptv.mobile.shared.playback.PlaybackLaunchResult
import com.uiptv.mobile.shared.settings.AndroidPreferencesRepository
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.resume
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

class AndroidAdMobManager(
    private val appContext: Application,
    private val preferences: AndroidPreferencesRepository,
    private val clockMillis: () -> Long = { System.currentTimeMillis() }
) {
    private val launches = Mutex()
    private var lastSeen = 0L
    private var players = 0
    private var adResumed = false
    private var visibilityChanged: ((Boolean) -> Unit)? = null

    init {
        appContext.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityCreated(activity: Activity, state: Bundle?) {
                if (activity is MpvEmbeddedPlayerActivity || activity is NativePlayerActivity) players++
            }

            override fun onActivityDestroyed(activity: Activity) {
                if (activity is MpvEmbeddedPlayerActivity || activity is NativePlayerActivity) players--
            }

            override fun onActivityResumed(activity: Activity) {
                if (activity is AdActivity) {
                    adResumed = true
                    visibilityChanged?.invoke(true)
                }
            }

            override fun onActivityPaused(activity: Activity) {
                if (activity is AdActivity) {
                    adResumed = false
                    visibilityChanged?.invoke(false)
                }
            }

            override fun onActivityStarted(activity: Activity) = Unit
            override fun onActivityStopped(activity: Activity) = Unit
            override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit
        })
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val sdkInitialized = AtomicBoolean(false)
    private var interstitialAd: InterstitialAd? = null
    private var loadedAt = 0L
    private var isLoadingAd = false
    private var retryJob: Job? = null
    private var retryAttempt = 0
    private var consentUpdateStarted = false
    @Volatile private var adsAllowedByConsent = false
    private var consentInformation: ConsentInformation? = null
    private val _privacyOptionsRequired = MutableStateFlow(false)
    val privacyOptionsRequired: StateFlow<Boolean> = _privacyOptionsRequired.asStateFlow()

    fun requestConsentAndInitialize(activity: Activity) {
        val information = UserMessagingPlatform.getConsentInformation(activity)
        consentInformation = information
        if (consentUpdateStarted) {
            applyConsentDecision(information)
            return
        }
        consentUpdateStarted = true
        information.requestConsentInfoUpdate(
            activity,
            ConsentRequestParameters.Builder().build(),
            {
                UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity) { formError ->
                    if (formError != null) {
                        AndroidAppLog.w("AdMob", "Consent form error: ${formError.message}")
                    }
                    applyConsentDecision(information)
                }
            },
            { requestError ->
                AndroidAppLog.w("AdMob", "Consent info update error: ${requestError.message}")
                applyConsentDecision(information)
            }
        )
        // Previously saved consent can allow requests while this session's update runs.
        applyConsentDecision(information)
    }

    suspend fun showPrivacyOptions(activity: Activity): Boolean =
        suspendCancellableCoroutine { continuation ->
            adsAllowedByConsent = false
            clearLoadedAds()
            UserMessagingPlatform.showPrivacyOptionsForm(activity) { formError ->
                consentInformation?.let(::applyConsentDecision)
                if (continuation.isActive) continuation.resume(formError == null)
            }
        }

    private fun applyConsentDecision(information: ConsentInformation) {
        updatePrivacyOptionsRequirement(information)
        adsAllowedByConsent = information.canRequestAds()
        if (adsAllowedByConsent) initializeAndPreload() else clearLoadedAds()
    }

    private fun updatePrivacyOptionsRequirement(information: ConsentInformation) {
        _privacyOptionsRequired.value = information.privacyOptionsRequirementStatus ==
            ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED
    }

    private fun initializeAndPreload() {
        if (sdkInitialized.compareAndSet(false, true)) {
            MobileAds.initialize(appContext) {
                scope.launch { preloadInterstitial() }
            }
        } else {
            scope.launch { preloadInterstitial() }
        }
    }

    private fun clearLoadedAds() {
        scope.launch {
            retryJob?.cancel()
            retryJob = null
            retryAttempt = 0
            interstitialAd = null
            isLoadingAd = false
        }
    }

    private fun preloadInterstitial() {
        if (!adsAllowedByConsent || interstitialAd != null || isLoadingAd) return
        val adUnitId = BuildConfig.ADMOB_INTERSTITIAL_AD_UNIT_ID
        if (adUnitId.isBlank()) return
        isLoadingAd = true
        InterstitialAd.load(
            appContext,
            adUnitId,
            AdRequest.Builder().build(),
            object : InterstitialAdLoadCallback() {
                override fun onAdLoaded(ad: InterstitialAd) {
                    isLoadingAd = false
                    if (!adsAllowedByConsent) return
                    retryAttempt = 0
                    retryJob?.cancel()
                    retryJob = null
                    loadedAt = SystemClock.elapsedRealtime()
                    interstitialAd = ad
                    AndroidAppLog.d("AdMob", "Interstitial ad loaded (debug=${BuildConfig.DEBUG})")
                }

                override fun onAdFailedToLoad(error: LoadAdError) {
                    isLoadingAd = false
                    interstitialAd = null
                    AndroidAppLog.w("AdMob", "Interstitial load failed (code=${error.code}): ${error.message}")
                    if (retryAttempt < 3) {
                        val delayMillis = when (retryAttempt) {
                            0 -> 5_000L
                            1 -> 15_000L
                            else -> 30_000L
                        }
                        retryAttempt += 1
                        retryJob?.cancel()
                        retryJob = scope.launch {
                            delay(delayMillis)
                            preloadInterstitial()
                        }
                    }
                }
            }
        )
    }

    // Only explicit playback launches enter here. Loading and cooldown expiry never show an ad.
    suspend fun runWithPreRollAd(
        activity: Activity,
        onProceed: suspend () -> PlaybackLaunchResult
    ): PlaybackLaunchResult = launches.withLock {
        val snapshot = preferences.load()
        withContext(Dispatchers.Main.immediate) {
            if (adsAllowedByConsent && activity.hasWindowFocus() && !activity.isFinishing && !activity.isDestroyed &&
                AdCooldownPolicy.shouldShowAd(
                    players > 0 || MobilePlaybackIndicator.current != null,
                    maxOf(lastSeen, snapshot.lastAdShownUtcMillis),
                    clockMillis()
                )
            ) {
                if (SystemClock.elapsedRealtime() - loadedAt >= 60 * 60_000L) interstitialAd = null
                val ad = interstitialAd
                if (ad == null) preloadInterstitial() else showInterstitial(activity, ad)
            }
        }
        onProceed()
    }

    private suspend fun showInterstitial(activity: Activity, ad: InterstitialAd) {
        interstitialAd = null
        val finished = CompletableDeferred<Unit>()
        val exposure = AdExposure()
        var timer: Job? = null
        var save: Job? = null

        fun recordSeen() {
            val timestamp = clockMillis()
            lastSeen = timestamp
            save = scope.launch {
                try {
                    preferences.saveLastAdShownUtcMillis(timestamp)
                } catch (error: java.io.IOException) {
                    AndroidAppLog.w("AdMob", "Could not persist ad cooldown: ${error.message}")
                }
            }
        }

        fun finish() {
            timer?.cancel()
            visibilityChanged = null
            ad.fullScreenContentCallback = null
            finished.complete(Unit)
            preloadInterstitial()
        }

        ad.fullScreenContentCallback = object : FullScreenContentCallback() {
            override fun onAdShowedFullScreenContent() {
                visibilityChanged = { visible ->
                    timer?.cancel()
                    val now = SystemClock.elapsedRealtime()
                    if (visible) {
                        val remaining = exposure.resume(now)
                        timer = scope.launch {
                            delay(remaining)
                            if (exposure.qualify()) recordSeen()
                        }
                    } else if (exposure.pause(now)) {
                        recordSeen()
                    }
                }
                if (adResumed) visibilityChanged?.invoke(true)
            }

            override fun onAdClicked() {
                if (exposure.qualify()) recordSeen()
            }

            override fun onAdDismissedFullScreenContent() {
                if (exposure.qualify()) recordSeen()
                finish()
            }

            override fun onAdFailedToShowFullScreenContent(adError: AdError) {
                AndroidAppLog.w("AdMob", "Interstitial failed to show: ${adError.message}")
                finish()
            }
        }
        try {
            ad.show(activity)
        } catch (error: RuntimeException) {
            AndroidAppLog.w("AdMob", "Unable to show interstitial: ${error.message}")
            finish()
        }
        finished.await()
        save?.join()
    }
}
