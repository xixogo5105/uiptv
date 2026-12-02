package com.uiptv.mobile.shared.browse

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class AndroidImdbMetadataServiceTest {
    @Test
    fun fetchesTmdbBackdropAndEpisodeStillForEnglishLocales() {
        val requests = mutableListOf<Pair<String, Map<String, String>>>()
        val service = AndroidImdbMetadataService(
            metadataEnabled = true,
            tmdbToken = "test-read-token",
            languageTag = "en-GB"
        ) { url, headers ->
            requests += url to headers
            when {
                url == "https://v2.sg.media-imdb.com/suggestion/d/dark.json" ->
                    """{"d":[{"id":"tt5753856","l":"Dark","q":"TV series"}]}"""
                url == "https://www.imdb.com/title/tt5753856/?language=en-GB" ->
                    """<script type="application/ld+json">{"name":"Dark","description":"IMDb synopsis"}</script>"""
                url == "https://v3-cinemeta.strem.io/meta/series/tt5753856.json" ->
                    """{"meta":{"name":"Dark","poster":"https://cinemeta.example/poster.jpg","description":"Cinemeta synopsis","moviedb_id":70523,"videos":[{"title":"Secrets","overview":"Cinemeta episode synopsis","thumbnail":"https://cinemeta.example/still.jpg","released":"2017-12-01","season":1,"episode":1}]}}"""
                url == "https://v3-cinemeta.strem.io/meta/movie/tt5753856.json" -> "{}"
                url == "https://api.themoviedb.org/3/tv/70523?language=en-GB" ->
                    """{"name":"Dark","overview":"TMDB synopsis","vote_average":8.7,"first_air_date":"2017-12-01","poster_path":"/poster.jpg","backdrop_path":"/backdrop.jpg","genres":[{"name":"Drama"}]}"""
                url == "https://api.themoviedb.org/3/tv/70523/season/1?language=en-GB" ->
                    """{"episodes":[{"name":"Secrets","overview":"TMDB episode synopsis","air_date":"2017-12-01","episode_number":1,"still_path":"/still.jpg"}]}"""
                else -> error("Unexpected metadata request: $url")
            }
        }

        val result = service.findSeriesDetails(
            title = "Dark",
            preferredImdbId = "",
            hints = listOf("Dark"),
            episodes = listOf(AndroidEpisodeMetadata(season = "1", episodeNumber = "1"))
        )

        assertEquals("https://image.tmdb.org/t/p/original/backdrop.jpg", result.backdrop)
        assertEquals("TMDB synopsis", result.plot)
        assertEquals(1, result.episodesMeta.size)
        assertEquals("TMDB episode synopsis", result.episodesMeta.single().plot)
        assertEquals("https://image.tmdb.org/t/p/original/still.jpg", result.episodesMeta.single().logo)
        assertTrue(requests.any { it.first == "https://api.themoviedb.org/3/tv/70523?language=en-GB" })
        assertTrue(requests.any { it.first == "https://api.themoviedb.org/3/tv/70523/season/1?language=en-GB" })
        assertTrue(requests.filter { it.first.startsWith("https://api.themoviedb.org/") }
            .all { it.second["Authorization"] == "Bearer test-read-token" })
    }
}
