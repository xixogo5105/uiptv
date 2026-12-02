package com.uiptv.util;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class EpisodeTitleFormatterTest {
    private String originalLanguageTag;

    @BeforeEach
    void captureLocale() {
        originalLanguageTag = I18n.getCurrentLanguageTag();
    }

    @AfterEach
    void restoreLocale() {
        I18n.setLocale(originalLanguageTag);
    }

    @Test
    void localizedUrduGenericTitleIsNotDuplicated() {
        I18n.setLocale("ur-PK");

        String displayTitle = EpisodeTitleFormatter.buildEpisodeDisplayTitle("2", "11", "دوسرا سیزن - قسط 11");

        assertEquals("دوسرا سیزن - گیارہویں قسط", displayTitle);
    }

    @Test
    void localizedUrduEpisodeOnlyGenericTitleIsNotDuplicated() {
        I18n.setLocale("ur-PK");

        String displayTitle = EpisodeTitleFormatter.buildEpisodeDisplayTitle("2", "11", "قسط 11");

        assertEquals("دوسرا سیزن - گیارہویں قسط", displayTitle);
    }

    @Test
    void nonGenericTitleIsRetained() {
        I18n.setLocale("en-US");

        String displayTitle = EpisodeTitleFormatter.buildEpisodeDisplayTitle("2", "11", "The One with the Lesbian Wedding");

        assertEquals("Season 2 - Episode 11: The One with the Lesbian Wedding", displayTitle);
    }

    @Test
    void existingSeasonEpisodeMarkersAreNotRepeated() {
        I18n.setLocale("en-US");

        assertEquals("IN - Gullak Season 5 - S05E01",
                EpisodeTitleFormatter.buildEpisodeDisplayTitle("5", "1", "IN - Gullak Season 5 - S05E01"));
        assertEquals("Season 5 - Episode 1: Pilot",
                EpisodeTitleFormatter.buildEpisodeDisplayTitle("05", "01", "Season 5 - Episode 1: Pilot"));
        assertEquals("Gullak 5x01 - Pilot",
                EpisodeTitleFormatter.buildEpisodeDisplayTitle("5", "1", "Gullak 5x01 - Pilot"));
        assertEquals("S05 E01 - Pilot",
                EpisodeTitleFormatter.buildEpisodeDisplayTitle("5", "1", "S05 E01 - Pilot"));
    }

    @Test
    void onlyMatchingSeasonAndEpisodeNumbersSuppressThePrefix() {
        I18n.setLocale("en-US");

        assertEquals("Episode 2: Season 01 - Episode 01: Pilot",
                EpisodeTitleFormatter.buildEpisodeDisplayTitle("1", "2", "Season 01 - Episode 01: Pilot"));
        assertEquals("Episode 2: Season 1: Pilot",
                EpisodeTitleFormatter.buildEpisodeDisplayTitle("1", "2", "Season 1: Pilot"));
    }

    @Test
    void genericEpisodePatternsAndLocalizedLabelsAreCollapsed() {
        I18n.setLocale("en-US");

        assertTrue(EpisodeTitleFormatter.isGenericEpisodeTitle("Episode 9"));
        assertTrue(EpisodeTitleFormatter.isGenericEpisodeTitle("ep 9"));
        assertTrue(EpisodeTitleFormatter.isGenericEpisodeTitle("e9"));
        assertTrue(EpisodeTitleFormatter.isGenericEpisodeTitle("Season 2 Episode 9"));
        assertTrue(EpisodeTitleFormatter.isGenericEpisodeTitle("Doosra season qist 9"));
        I18n.setLocale("ur-PK");
        assertTrue(EpisodeTitleFormatter.isGenericEpisodeTitle("قسط 11"));
        assertFalse(EpisodeTitleFormatter.isGenericEpisodeTitle("The Finale"));

        I18n.setLocale("en-US");
        assertEquals("Season 2 - Episode 11", EpisodeTitleFormatter.buildEpisodeDisplayTitle("2", "11", "Season 2 - Episode 11"));
        assertEquals("Season 1 - Episode 5", EpisodeTitleFormatter.buildEpisodeDisplayTitle("", "5", ""));
    }
}
