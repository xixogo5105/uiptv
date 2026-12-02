package com.uiptv.util;

import java.text.Normalizer;
import java.util.List;
import java.util.Locale;
import java.util.regex.Pattern;

import static com.uiptv.util.StringUtils.isBlank;

public final class EpisodeTitleFormatter {
    private static final Pattern SEASON_MARKER_PATTERN = Pattern.compile("(?i)\\bseason\\s*0*(\\d+)\\b");
    private static final Pattern SHORT_SEASON_MARKER_PATTERN = Pattern.compile("(?i)\\bs\\s*0*(\\d+)\\b");
    private static final Pattern EPISODE_MARKER_PATTERN = Pattern.compile("(?i)\\b(?:episode|ep)\\.?\\s*#?\\s*0*(\\d+)\\b");
    private static final Pattern SHORT_EPISODE_MARKER_PATTERN = Pattern.compile("(?i)\\be\\s*0*(\\d+)\\b");
    private static final Pattern SEASON_EPISODE_MARKER_PATTERN = Pattern.compile("(?i)(?:\\bseason\\s*|\\bs\\s*)0*(\\d+)\\s*(?:[-:._ /]*\\s*(?:episode|ep|e)\\.?\\s*#?\\s*|x\\s*)0*(\\d+)\\b");
    private static final Pattern COMPACT_SEASON_EPISODE_MARKER_PATTERN = Pattern.compile("(?i)\\b0*(\\d+)\\s*x\\s*0*(\\d+)\\b");
    private static final List<String> ORDINAL_URDU_PREFIXES = List.of(
            "pehla", "pehli", "doosra", "doosri", "teesra", "teesri",
            "chautha", "chauthi", "paanchva", "paanchvi", "paanchwa", "paanchwi",
            "chhata", "chhati", "saatva", "saatvi", "aathva", "aathvi",
            "nauva", "nauvi", "dasva", "dasvi"
    );
    private static final List<String> EPISODE_WORDS = List.of("qist", "kist", "episode", "ep", "kadi");

    private EpisodeTitleFormatter() {
    }

    public static String buildEpisodeDisplayTitle(String season, String episodeNumber, String title) {
        String normalizedSeason = isBlank(season) ? "1" : season;
        String originalTitle = safe(title).trim();
        boolean hasSeasonMarker = containsMatchingSeasonMarker(originalTitle, normalizedSeason);
        boolean hasEpisodeMarker = containsMatchingEpisodeMarker(originalTitle, episodeNumber);
        if (containsMatchingSeasonAndEpisode(originalTitle, normalizedSeason, episodeNumber)
                || (hasSeasonMarker && hasEpisodeMarker)) {
            return originalTitle;
        }
        String seasonLabel = hasSeasonMarker ? "" : I18n.formatSeasonLabel(normalizedSeason);
        String episodeLabel = hasEpisodeMarker ? "" : I18n.formatEpisodeLabel(episodeNumber);
        String prefix = List.of(seasonLabel, episodeLabel).stream()
                .filter(label -> !isBlank(label))
                .reduce((left, right) -> left + " - " + right)
                .orElse("");
        String cleanTitle = stripGenericEpisodeTitle(normalizedSeason, episodeNumber, originalTitle);
        cleanTitle = stripLeadingEpisodeMarker(normalizedSeason, episodeNumber, cleanTitle);
        if (isBlank(cleanTitle)) {
            return prefix;
        }
        return isBlank(prefix) ? cleanTitle : prefix + ": " + cleanTitle;
    }

    private static boolean containsMatchingSeasonMarker(String title, String season) {
        String normalizedTitle = normalizeDigitsToAscii(title);
        String expected = normalizedNumber(season);
        return containsNumber(SEASON_MARKER_PATTERN, normalizedTitle, expected)
                || containsNumber(SHORT_SEASON_MARKER_PATTERN, normalizedTitle, expected);
    }

    private static boolean containsMatchingEpisodeMarker(String title, String episode) {
        String normalizedTitle = normalizeDigitsToAscii(title);
        String expected = normalizedNumber(episode);
        return containsNumber(EPISODE_MARKER_PATTERN, normalizedTitle, expected)
                || containsNumber(SHORT_EPISODE_MARKER_PATTERN, normalizedTitle, expected);
    }

    private static boolean containsMatchingSeasonAndEpisode(String title, String season, String episodeNumber) {
        String normalizedTitle = normalizeDigitsToAscii(title);
        String expectedSeason = normalizedNumber(season);
        String expectedEpisode = normalizedNumber(episodeNumber);
        if (isBlank(expectedSeason) || isBlank(expectedEpisode)) {
            return false;
        }

        var matcher = SEASON_EPISODE_MARKER_PATTERN.matcher(normalizedTitle);
        while (matcher.find()) {
            if (expectedSeason.equals(normalizedNumber(matcher.group(1)))
                    && expectedEpisode.equals(normalizedNumber(matcher.group(2)))) {
                return true;
            }
        }

        matcher = COMPACT_SEASON_EPISODE_MARKER_PATTERN.matcher(normalizedTitle);
        while (matcher.find()) {
            if (expectedSeason.equals(normalizedNumber(matcher.group(1)))
                    && expectedEpisode.equals(normalizedNumber(matcher.group(2)))) {
                return true;
            }
        }

        return false;
    }

    private static boolean containsNumber(Pattern pattern, String title, String expected) {
        var matcher = pattern.matcher(title);
        while (matcher.find()) {
            if (expected.equals(normalizedNumber(matcher.group(1)))) {
                return true;
            }
        }
        return false;
    }

    private static String normalizedNumber(String value) {
        String digits = normalizeDigitsToAscii(safe(value)).replaceAll("\\D+", "");
        if (isBlank(digits)) {
            return "";
        }
        try {
            return Long.toString(Long.parseLong(digits));
        } catch (NumberFormatException _) {
            return digits.replaceFirst("^0+(?!$)", "");
        }
    }

    public static boolean isGenericEpisodeTitle(String title) {
        String value = safe(title).trim();
        if (isBlank(value)) {
            return true;
        }
        String normalized = normalizeAsciiWords(value);
        return matchesSimpleEpisodeNumber(normalized)
                || matchesOrdinalSeasonEpisode(normalized)
                || matchesSeasonEpisode(normalized)
                || matchesLocalizedEpisodeWordTitle(normalized);
    }

    static String stripGenericEpisodeTitle(String season, String episodeNumber, String title) {
        String value = safe(title).trim();
        if (isBlank(value)) {
            return "";
        }
        if (isGenericEpisodeTitle(value) || matchesLocalizedDisplayLabel(season, episodeNumber, value)) {
            return "";
        }
        return value;
    }

    static String stripLeadingEpisodeMarker(String season, String episodeNumber, String title) {
        String value = safe(title).trim();
        if (isBlank(value)) {
            return "";
        }
        String seasonDigits = normalizeDigitsToAscii(safe(season)).replaceAll("\\D+", "");
        String episodeDigits = normalizeDigitsToAscii(safe(episodeNumber)).replaceAll("\\D+", "");
        if (isBlank(episodeDigits)) {
            return value;
        }
        String cleaned = value;
        String separator = "\\s*[-:]*\\s*";
        if (!isBlank(seasonDigits)) {
            cleaned = cleaned.replaceFirst("(?i)^\\s*season\\s*" + seasonDigits + "\\s*(?:episode|ep|e)\\s*" + episodeDigits + "\\b" + separator, "");
            cleaned = cleaned.replaceFirst("(?i)^\\s*s\\s*" + seasonDigits + "\\s*e\\s*" + episodeDigits + "\\b" + separator, "");
            cleaned = cleaned.replaceFirst("(?i)^\\s*" + seasonDigits + "\\s*x\\s*" + episodeDigits + "\\b" + separator, "");
        }
        cleaned = cleaned.replaceFirst("(?i)^\\s*(?:episode|ep|e)\\s*" + episodeDigits + "\\b" + separator, "");
        return cleaned.trim();
    }

    static boolean matchesLocalizedDisplayLabel(String season, String episodeNumber, String title) {
        String normalizedTitle = normalizeForComparison(title);
        if (isBlank(normalizedTitle)) {
            return true;
        }
        String normalizedSeason = isBlank(season) ? "1" : season;
        String seasonLabel = I18n.formatSeasonLabel(normalizedSeason);
        String episodeLabel = I18n.formatEpisodeLabel(episodeNumber);
        String numericSeasonLabel = I18n.tr("autoSeasonNumber", I18n.formatNumber(normalizedSeason));
        String numericEpisodeLabel = I18n.tr("autoEpisodeNumber", I18n.formatNumber(isBlank(episodeNumber) ? "-" : episodeNumber));

        for (String candidate : List.of(
                seasonLabel + " - " + episodeLabel,
                seasonLabel + ": " + episodeLabel,
                seasonLabel + " " + episodeLabel,
                seasonLabel + "  " + episodeLabel,
                episodeLabel,
                seasonLabel + " - " + numericEpisodeLabel,
                seasonLabel + ": " + numericEpisodeLabel,
                seasonLabel + " " + numericEpisodeLabel,
                numericSeasonLabel + " - " + numericEpisodeLabel,
                numericSeasonLabel + ": " + numericEpisodeLabel,
                numericSeasonLabel + " " + numericEpisodeLabel,
                numericSeasonLabel + " - " + episodeLabel,
                numericSeasonLabel + ": " + episodeLabel,
                numericSeasonLabel + " " + episodeLabel,
                numericEpisodeLabel
        )) {
            if (normalizeForComparison(candidate).equals(normalizedTitle)) {
                return true;
            }
        }
        String localizedEpisodeWord = localizedEpisodeWord(episodeLabel);
        if (!isBlank(localizedEpisodeWord)) {
            String genericLocalizedEpisode = localizedEpisodeWord + " " + I18n.formatNumber(episodeNumber);
            if (normalizeForComparison(genericLocalizedEpisode).equals(normalizedTitle)) {
                return true;
            }
        }
        return false;
    }

    static String normalizeForComparison(String value) {
        String normalized = Normalizer.normalize(normalizeDigitsToAscii(safe(value)), Normalizer.Form.NFKC)
                .toLowerCase(I18n.getCurrentLocale());
        return normalized.replaceAll("[^\\p{L}\\p{N}]+", " ")
                .replaceAll("\\s+", " ")
                .trim();
    }

    private static String normalizeDigitsToAscii(String value) {
        StringBuilder out = new StringBuilder(value.length());
        for (int i = 0; i < value.length(); i++) {
            char ch = value.charAt(i);
            if (Character.isDigit(ch)) {
                int numeric = Character.getNumericValue(ch);
                if (numeric >= 0 && numeric <= 9) {
                    out.append((char) ('0' + numeric));
                    continue;
                }
            }
            out.append(ch);
        }
        return out.toString();
    }

    private static String safe(String value) {
        return value == null ? "" : value;
    }

    private static String normalizeAsciiWords(String value) {
        return normalizeDigitsToAscii(safe(value))
                .toLowerCase(Locale.ROOT)
                .replace('.', ' ')
                .replace(':', ' ')
                .replace('-', ' ')
                .trim()
                .replaceAll("\\s+", " ");
    }

    private static boolean matchesSimpleEpisodeNumber(String value) {
        if (value.matches("^episode\\s+\\d+$")) {
            return true;
        }
        if (value.matches("^ep\\s+\\d+$")) {
            return true;
        }
        return value.matches("^e\\d+$");
    }

    private static boolean matchesOrdinalSeasonEpisode(String value) {
        String[] parts = value.split(" ");
        if (parts.length != 4 || !"season".equals(parts[1]) || !isEpisodeWord(parts[2])) {
            return false;
        }
        return ORDINAL_URDU_PREFIXES.contains(parts[0]) && isDigits(parts[3]);
    }

    private static boolean matchesSeasonEpisode(String value) {
        String[] parts = value.split(" ");
        if (parts.length != 4 || !"season".equals(parts[0]) || !isEpisodeWord(parts[2])) {
            return false;
        }
        return isDigits(parts[1]) && isDigits(parts[3]);
    }

    private static boolean isEpisodeWord(String value) {
        return EPISODE_WORDS.contains(value);
    }

    private static boolean isDigits(String value) {
        return !isBlank(value) && value.chars().allMatch(Character::isDigit);
    }

    private static boolean matchesLocalizedEpisodeWordTitle(String normalizedTitle) {
        String localizedEpisodeWord = localizedEpisodeWord(I18n.formatEpisodeLabel("11"));
        if (isBlank(localizedEpisodeWord)) {
            return false;
        }
        return normalizedTitle.matches("^" + Pattern.quote(localizedEpisodeWord) + "\\s+\\d+$");
    }

    private static String localizedEpisodeWord(String episodeLabel) {
        String normalizedLabel = normalizeForComparison(episodeLabel);
        if (isBlank(normalizedLabel)) {
            return "";
        }
        String[] parts = normalizedLabel.split(" ");
        if (parts.length < 2) {
            return "";
        }
        String lastWord = parts[parts.length - 1];
        return lastWord.chars().anyMatch(Character::isLetter) ? lastWord : "";
    }
}
